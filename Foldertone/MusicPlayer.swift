import AVFoundation
import MediaPlayer
import OSLog
import Observation
import UIKit

@MainActor @Observable
final class MusicPlayer {
  private(set) var current: Track?
  private(set) var isPlaying = false
  private(set) var isLoading = false
  private(set) var elapsed: Double = 0
  private(set) var completedTracksCount = 0
  var errorMessage: String?
  @ObservationIgnored private let player = AVPlayer()
  private(set) var queue = PlaybackQueue()
  private(set) var repeatMode = RepeatMode.off
  @ObservationIgnored private var context = PlaybackContext.selection
  @ObservationIgnored private var timer: Any?
  @ObservationIgnored private var observation: NSKeyValueObservation?
  @ObservationIgnored private var itemObservation: NSKeyValueObservation?
  @ObservationIgnored private var endObserver: NSObjectProtocol?
  @ObservationIgnored private var rateObserver: NSObjectProtocol?
  @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
  /// Set only when a call or another app stopped the music, never when the person paused it.
  @ObservationIgnored private var wasInterrupted = false
  @ObservationIgnored private let log = Logger(subsystem: Logger.subsystem, category: "Playback")

  init() {
    observation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
      let status = player.timeControlStatus
      Task { @MainActor in
        self?.isPlaying = status == .playing
        self?.isLoading = status == .waitingToPlayAtSpecifiedRate
        self?.updateNowPlaying()
      }
    }
    timer = player.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
    ) { [weak self] time in
      Task { @MainActor in
        self?.elapsed = time.seconds.isFinite ? time.seconds : 0
        self?.updateNowPlaying()
      }
    }
    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
    ) { [weak self] note in
      guard let item = note.object as? AVPlayerItem else { return }
      Task { @MainActor in
        guard let self, item === self.player.currentItem else { return }
        ReviewPrompt.recordCompletedTrack()
        self.completedTracksCount += 1
        self.next(automatically: true)
      }
    }
    let reasonKey = AVPlayer.rateDidChangeReasonKey
    rateObserver = NotificationCenter.default.addObserver(
      forName: AVPlayer.rateDidChangeNotification, object: nil, queue: .main
    ) { [weak self] note in
      let reason = note.userInfo?[reasonKey] as? AVPlayer.RateDidChangeReason
      Task { @MainActor in self?.wasInterrupted = reason == .audioSessionInterrupted }
    }
    interruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
    ) { [weak self] note in
      let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
      guard AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
      else { return }
      Task { @MainActor in
        guard let self, self.wasInterrupted else { return }
        self.resume()
      }
    }
    let commands = MPRemoteCommandCenter.shared()
    commands.playCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.resume() }
      return .success
    }
    commands.pauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.pause() }
      return .success
    }
    commands.togglePlayPauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.toggle() }
      return .success
    }
    commands.nextTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.next() }
      return .success
    }
    commands.previousTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.previous() }
      return .success
    }
    commands.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      let position = event.positionTime
      Task { @MainActor in self?.seek(to: position) }
      return .success
    }
  }

  var isShuffled: Bool { queue.isShuffled }
  var upNext: [Track] {
    guard let current, let index = queue.tracks.firstIndex(where: { $0.id == current.id }) else {
      return []
    }
    let rest = queue.tracks.dropFirst(index + 1)
    // Repeating the playlist starts it over, so its beginning is what comes next.
    return repeatMode == .playlist ? Array(rest + queue.tracks.prefix(index)) : Array(rest)
  }

  /// Plays a chosen track, then the rest in the order mode last chosen in the player.
  func play(_ track: Track, in tracks: [Track], context: PlaybackContext = .selection) {
    self.context = context
    queue.begin(tracks, starting: track, shuffled: queue.isShuffled)
    start(track)
  }

  /// Plays every track in the order mode last chosen in the player.
  func playAll(_ tracks: [Track], context: PlaybackContext = .selection) {
    guard let first = queue.isShuffled ? tracks.randomElement() : tracks.first else { return }
    play(first, in: tracks, context: context)
  }

  func toggleShuffle() {
    guard let current else { return }
    queue.toggleShuffle(keeping: current.id)
  }

  func cycleRepeat() { repeatMode = repeatMode.next }
  func playQueued(_ track: Track) { start(track) }

  private func start(_ track: Track) {
    do {
      try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
      try AVAudioSession.sharedInstance().setActive(true)
      current = track
      elapsed = 0
      errorMessage = nil
      let item = AVPlayerItem(url: track.url)
      itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
        guard item.status == .failed else { return }
        let reason = item.error.map { String(describing: $0) } ?? "unknown"
        Task { @MainActor in
          guard let self else { return }
          self.log.error("Audio item failed: \(reason, privacy: .public)")
          // Otherwise the player waits for the broken item and the screen says it is loading.
          self.player.pause()
          self.errorMessage = String(localized: "This audio file could not be played.")
        }
      }
      player.replaceCurrentItem(with: item)
      player.play()
      updateNowPlaying()
    } catch {
      log.error("Playback failed: \(error, privacy: .public)")
      errorMessage = error.localizedDescription
    }
  }

  func toggle() { player.rate == 0 ? resume() : pause() }
  func reconcile(with tracks: [Track], playlists: [Playlist] = []) {
    let catalog = tracks.byID
    switch context {
    case .library:
      queue.reconcile(with: tracks)
    case .playlist(let id):
      let ids = playlists.first(where: { $0.id == id })?.trackIDs ?? []
      queue.reconcile(with: ids.compactMap { catalog[$0] })
    case .selection:
      queue.reconcile(with: queue.ordered.compactMap { catalog[$0.id] })
    }
    guard let current else { return }
    guard let updated = catalog[current.id], queue.tracks.contains(where: { $0.id == current.id })
    else {
      player.pause()
      player.replaceCurrentItem(with: nil)
      itemObservation = nil
      self.current = nil
      elapsed = 0
      isPlaying = false
      isLoading = false
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      do {
        try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      } catch {
        log.warning(
          "Deactivating the removed track's audio session failed: \(error, privacy: .public)")
      }
      return
    }
    if updated.filename != current.filename {
      let wasPlaying = player.rate != 0 || isLoading
      let position = elapsed
      start(updated)
      seek(to: position)
      if !wasPlaying { pause() }
    } else {
      self.current = updated
      updateNowPlaying()
    }
  }
  func pause() {
    wasInterrupted = false
    player.pause()
  }
  func resume() {
    guard let current else { return }
    do {
      try AVAudioSession.sharedInstance().setActive(true)
      if elapsed >= current.duration - 0.5 { seek(to: 0) }
      player.play()
    } catch {
      log.error("Resuming playback failed: \(error, privacy: .public)")
      errorMessage = error.localizedDescription
    }
  }
  /// Starts the current track again without changing the queue or its order.
  func restart() {
    seek(to: 0)
    resume()
  }

  func seek(to seconds: Double) {
    // Shown at once, so a released slider does not jump back until the player reports the time.
    elapsed = max(0, min(seconds, current?.duration ?? 0))
    player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600))
  }
  func next(automatically: Bool = false) {
    guard let current else { return }
    if let next = queue.next(
      after: current.id, automatically: automatically, repeatMode: repeatMode)
    {
      start(next)
    } else {
      pause()
    }
  }
  func previous() {
    guard let current else { return }
    if elapsed > 3 {
      seek(to: 0)
    } else if let previous = queue.previous(before: current.id) {
      start(previous)
    }
  }
  @ObservationIgnored private var cachedArtworkFilename: String?
  @ObservationIgnored private var cachedArtwork: MPMediaItemArtwork?

  private func updateNowPlaying() {
    guard let current else { return }
    if current.artworkFilename != cachedArtworkFilename {
      cachedArtworkFilename = current.artworkFilename
      cachedArtwork = nil
      if let name = current.artworkFilename,
        let image = UIImage(
          contentsOfFile: LibraryStorage.directory.appendingPathComponent(name).path)
      {
        cachedArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
      }
    }
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: current.title,
      MPMediaItemPropertyArtist: current.displayArtist,
      MPMediaItemPropertyPlaybackDuration: current.duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: player.rate,
    ]
    if let album = current.album { info[MPMediaItemPropertyAlbumTitle] = album }
    if let artwork = cachedArtwork { info[MPMediaItemPropertyArtwork] = artwork }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }
}
