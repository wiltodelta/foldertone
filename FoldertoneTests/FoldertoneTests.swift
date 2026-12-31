import CryptoKit
import Foundation
import ImageIO

#if !SYNC_STANDALONE
  import AVFoundation
  import XCTest
  @testable import Foldertone

  final class FoldertoneTests: XCTestCase {
    @MainActor func testCoordinatedChangesRefreshWithoutPolling() async throws {
      try await SyncScenarios.eventDrivenChanges()
    }
    func testFormatsAndEmbeddedMetadata() async throws {
      try await SyncScenarios.formatsAndMetadata()
    }
    func testLegacyTagEncodingsAreDecoded() async throws {
      try await SyncScenarios.tagEncodings()
    }
    func testShuffleRepeatAndQueueReconciliation() throws { try SyncScenarios.playbackOrder() }

    func testRecursiveSyncHandlesAddDeleteRenameMoveAndReplace() async throws {
      try await SyncScenarios.recursiveChanges()
    }
    func testUnavailableSourceDoesNotEraseItsPlaylist() async throws {
      try await SyncScenarios.unavailableSource()
    }
    func testOverlappingSourcesDoNotDuplicateTracks() async throws {
      try await SyncScenarios.overlappingSources()
    }
    func testOriginalIndexMigratesAndIsSavedAtomically() async throws {
      try await SyncScenarios.legacyIndex()
    }
    @MainActor func testFoldersBecomePlaylistsAndSingleFileRequestsPlayback() async throws {
      try await SyncScenarios.playlistsAndFiles()
    }
    @MainActor func testSongsFormAlbumsAndArtists() async throws {
      try await SyncScenarios.albumsAndArtists()
    }
    func testCoverColorsKeepTextReadable() throws { try SyncScenarios.coverTints() }
    @MainActor func testRemovedSongsStayRemovedUntilRestored() async throws {
      try await SyncScenarios.removedSongs()
    }
    func testReviewPromptRespectsThresholdVersionCooldownAndIsolation() throws {
      try SyncScenarios.reviewPromptGating()
    }
    @MainActor func testSourceManagementPreservesOriginalsAndSharedTracks() async throws {
      try await SyncScenarios.sourceManagement()
    }
    @MainActor func testMissingCoversAreFoundAndForgotten() async throws {
      try await SyncScenarios.missingCovers()
    }
    func testOnlyConfidentCoverMatchesAreUsed() async throws {
      try await SyncScenarios.coverMatching()
    }
    func testOnlyUnusedOfflineCopiesAreRemoved() async throws {
      try await SyncScenarios.cacheCleanup()
    }
    func testUnreadableSubfolderDoesNotLookLikeDeletion() async throws {
      try await SyncScenarios.incompleteEnumeration()
    }
    @MainActor func testPlayerReconcilesRenamesAndRemovals() async throws {
      let sample = try SampleLibrary.create()
      let result = try await FolderImporter().synchronize(
        [SyncSource(id: "player", url: sample)], previous: LibraryIndex())
      let track = try XCTUnwrap(result.index.tracks.first)
      let player = MusicPlayer()
      player.play(track, in: [track])
      let renamed = Track(
        id: track.id, title: "After", artist: track.artist, filename: track.filename,
        sourceSignature: track.sourceSignature, duration: track.duration)
      player.reconcile(with: [renamed])
      XCTAssertEqual(player.current?.title, "After")
      player.reconcile(with: [])
      XCTAssertNil(player.current)
      XCTAssertFalse(player.isPlaying)
    }

    @MainActor func testPlayAllKeepsTheChosenShuffleMode() async throws {
      let sample = try SampleLibrary.create()
      let tracks = try await FolderImporter().synchronize(
        [SyncSource(id: "play-all", url: sample)], previous: LibraryIndex()
      ).index.tracks
      XCTAssertGreaterThan(tracks.count, 1)
      let player = MusicPlayer()
      player.playAll(tracks)
      XCTAssertFalse(player.isShuffled)
      XCTAssertEqual(player.current?.id, tracks.first?.id)
      XCTAssertEqual(player.upNext.map(\.id), tracks.dropFirst().map(\.id))
      player.toggleShuffle()
      player.playAll(tracks)
      XCTAssertTrue(player.isShuffled, "Play All must keep shuffle chosen in the player")
      let played = [player.current?.id].compactMap { $0 } + player.upNext.map(\.id)
      XCTAssertEqual(played.sorted(), tracks.map(\.id).sorted())
      let last = try XCTUnwrap(tracks.last)
      player.play(last, in: tracks)
      XCTAssertTrue(player.isShuffled, "Choosing a song must keep shuffle too")
      XCTAssertEqual(player.current?.id, last.id)
    }

    @MainActor func testUpNextFollowsPlaylistRepeat() async throws {
      let sample = try SampleLibrary.create()
      let tracks = try await FolderImporter().synchronize(
        [SyncSource(id: "up-next", url: sample)], previous: LibraryIndex()
      ).index.tracks
      let player = MusicPlayer()
      player.play(try XCTUnwrap(tracks.last), in: tracks)
      XCTAssertTrue(player.upNext.isEmpty)
      player.cycleRepeat()
      XCTAssertEqual(
        player.upNext.map(\.id), tracks.dropLast().map(\.id),
        "A repeated playlist starts over after its last song")
      player.pause()
      player.seek(to: 7)
      XCTAssertEqual(player.elapsed, 7, "The slider must stay where it was released")
    }

    @MainActor func testInterruptedPlaybackResumesUnlessPaused() async throws {
      let sample = try SampleLibrary.create()
      let tracks = try await FolderImporter().synchronize(
        [SyncSource(id: "interruption", url: sample)], previous: LibraryIndex()
      ).index.tracks
      let player = MusicPlayer()
      player.play(try XCTUnwrap(tracks.first), in: tracks)
      try await SyncScenarios.eventually { player.isPlaying }
      player.pause()
      try await SyncScenarios.eventually { !player.isPlaying }

      func interrupt() {
        NotificationCenter.default.post(
          name: AVPlayer.rateDidChangeNotification, object: nil,
          userInfo: [
            AVPlayer.rateDidChangeReasonKey: AVPlayer.RateDidChangeReason.audioSessionInterrupted
          ])
      }
      func endInterruption() {
        NotificationCenter.default.post(
          name: AVAudioSession.interruptionNotification, object: nil,
          userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume
              .rawValue,
          ])
      }
      endInterruption()
      try await Task.sleep(for: .milliseconds(500))
      XCTAssertFalse(player.isPlaying, "Music the person paused must stay paused")
      interrupt()
      endInterruption()
      try await SyncScenarios.eventually { player.isPlaying }
      player.pause()
    }

    func testClockTextCountsHours() {
      XCTAssertEqual(189.0.clockText, "3:09")
      XCTAssertEqual(4530.0.clockText, "1:15:30")
    }
  }
#endif

// The same scenarios run in XCTest and in the isolated host runner when CoreSimulator is unavailable.
enum SyncScenarios {
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }
  private static func check(
    _ condition: @autoclosure () throws -> Bool, _ message: String,
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let passed = try condition()
    if !passed { throw Failure(description: "\(file):\(line): \(message)") }
  }

  private struct Fixture {
    let root: URL
    let a: URL
    let b: URL
    let samples: [URL]
    init() throws {
      root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "FoldertoneTests-\(UUID().uuidString)", isDirectory: true)
      a = root.appendingPathComponent("Music", isDirectory: true)
      b = root.appendingPathComponent("Other music", isDirectory: true)
      try FileManager.default.createDirectory(
        at: a.appendingPathComponent("Nested/Deep", isDirectory: true),
        withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
      samples = try FileManager.default.contentsOfDirectory(
        at: SampleLibrary.create(), includingPropertiesForKeys: nil
      )
      .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
      try FileManager.default.copyItem(at: samples[0], to: a.appendingPathComponent("One.wav"))
      try FileManager.default.copyItem(
        at: samples[1], to: a.appendingPathComponent("Nested/Deep/Two.wav"))
      try FileManager.default.copyItem(at: samples[2], to: b.appendingPathComponent("Three.wav"))
    }
    func cleanup() { try? FileManager.default.removeItem(at: root) }
  }

  static func recursiveChanges() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let importer = FolderImporter()
    let source = [SyncSource(id: "music", url: f.a)]
    var state = try await importer.synchronize(source, previous: LibraryIndex()).index
    try check(state.tracks.count == 2, "Initial recursive snapshot must include the deep track")
    try check(
      try LibraryStorage.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        .isExcludedFromBackup == true,
      "Playback copies must stay out of iCloud Backup")
    let two = try track("Two", in: state)
    let renamed = f.a.appendingPathComponent("Nested/Deep/Renamed.wav")
    try FileManager.default.moveItem(
      at: f.a.appendingPathComponent("Nested/Deep/Two.wav"), to: renamed)
    state = try await importer.synchronize(source, previous: state).index
    let renamedTrack = try track("Renamed", in: state)
    try check(
      renamedTrack.id == two.id && renamedTrack.filename == two.filename,
      "Rename must update the title without duplicating or interrupting cached audio")
    let moved = f.a.appendingPathComponent("Moved/Even deeper/Tune.wav")
    try FileManager.default.createDirectory(
      at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: renamed, to: moved)
    state = try await importer.synchronize(source, previous: state).index
    try check(
      try track("Tune", in: state).id == two.id,
      "Move into a nested folder must retain track identity")
    try FileManager.default.removeItem(at: f.a.appendingPathComponent("One.wav"))
    state = try await importer.synchronize(source, previous: state).index
    try check(
      state.tracks.count == 1 && state.tracks[0].title == "Tune",
      "Confirmed file deletion must remove its track")
    let hidden = f.a.appendingPathComponent(".Hidden/Three.wav")
    try FileManager.default.createDirectory(
      at: hidden.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: f.samples[2], to: hidden)
    state = try await importer.synchronize(source, previous: state).index
    try check(
      state.tracks.count == 2, "New files in nested hidden folders must appear in the flat playlist"
    )
    let previousHash = try track("Tune", in: state).contentHash
    try Data(contentsOf: f.samples[0]).write(to: moved, options: .atomic)
    state = try await importer.synchronize(source, previous: state).index
    let replaced = try track("Tune", in: state)
    try check(
      replaced.id == two.id && replaced.contentHash != previousHash,
      "Replacing audio must update the offline copy")
    try Data("not audio".utf8).write(to: moved, options: .atomic)
    let unreadable = try await importer.synchronize(source, previous: state)
    try check(
      unreadable.failures > 0 && unreadable.index.tracks.contains(replaced),
      "An unreadable existing file must retain its last good audio")
    try FileManager.default.removeItem(at: hidden.deletingLastPathComponent())
    state = try await importer.synchronize(source, previous: unreadable.index).index
    try check(state.tracks.count == 1, "Deleting a subfolder must remove all its tracks")
    let saved = try LibraryIndex.load()
    try check(saved == state, "Persisted snapshot must match the live catalog")
    let midi = f.b.appendingPathComponent("Song.mid")
    try Data("MThd".utf8).write(to: midi)
    let mixed = try await importer.synchronize(
      [SyncSource(id: "mixed", url: f.b)], previous: LibraryIndex())
    try check(
      mixed.failures == 0 && mixed.index.tracks.map(\.title) == ["Three"],
      "Audio iOS cannot decode must not mark its folder as unavailable")
    let chosen = try await importer.synchronize(
      [SyncSource(id: "midi", url: midi)], previous: LibraryIndex())
    try check(chosen.failures == 1, "Choosing such a file itself must report the failure")
  }

  static func unavailableSource() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let importer = FolderImporter()
    let sources = [SyncSource(id: "a", url: f.a), SyncSource(id: "b", url: f.b)]
    let before = try await importer.synchronize(sources, previous: LibraryIndex()).index
    let disconnected = f.root.appendingPathComponent("Disconnected", isDirectory: true)
    try FileManager.default.moveItem(at: f.a, to: disconnected)
    try FileManager.default.removeItem(at: f.b.appendingPathComponent("Three.wav"))
    let unavailable = try await importer.synchronize(sources, previous: before)
    try check(
      unavailable.failures > 0 && unavailable.index.tracks.count == 2,
      "A failed root must keep its tracks while a readable root removes deleted tracks")
    try check(
      unavailable.index.memberships["a"] == before.memberships["a"]
        && unavailable.index.memberships["b"] == [], "Root snapshots must be independent")
    let restored = try LibraryIndex.load()
    try check(restored == unavailable.index, "Offline memberships must survive restart")
    try FileManager.default.moveItem(at: disconnected, to: f.a)
    try FileManager.default.removeItem(at: f.a.appendingPathComponent("One.wav"))
    let reconnected = try await importer.synchronize(sources, previous: restored)
    try check(
      reconnected.failures == 0 && reconnected.index.tracks.count == 1,
      "Reconnected root must reconcile deletions")
  }

  static func overlappingSources() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let importer = FolderImporter()
    let sources = [
      SyncSource(id: "a", url: f.a),
      SyncSource(id: "nested", url: f.a.appendingPathComponent("Nested", isDirectory: true)),
      SyncSource(id: "file", url: f.a.appendingPathComponent("One.wav")),
    ]
    let before = try await importer.synchronize(sources, previous: LibraryIndex()).index
    try check(
      before.tracks.count == 2 && before.memberships["a"]?.count == 2
        && before.memberships["nested"]?.count == 1 && before.memberships["file"]?.count == 1,
      "Overlapping sources must share tracks and retain separate flat memberships")
    let repeated = try await importer.synchronize(sources.reversed(), previous: before).index
    try check(repeated == before, "Source order and repeat scanning must not change the catalog")
    try FileManager.default.removeItem(at: f.a.appendingPathComponent("Nested/Deep/Two.wav"))
    let deleted = try await importer.synchronize(sources, previous: repeated).index
    try check(
      deleted.tracks.count == 1 && deleted.memberships["nested"] == [],
      "Deletion must reconcile every overlapping playlist")
  }

  static func legacyIndex() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let importer = FolderImporter()
    let source = [SyncSource(id: "a", url: f.a)]
    let current = try await importer.synchronize(source, previous: LibraryIndex()).index
    guard let enumerator = FileManager.default.enumerator(at: f.a, includingPropertiesForKeys: nil)
    else { throw Failure(description: "Missing fixture enumerator") }
    let urls = enumerator.allObjects.compactMap { $0 as? URL }
    let legacy = try current.tracks.map { track in
      guard
        let url = urls.first(where: { $0.deletingPathExtension().lastPathComponent == track.title })
      else { throw Failure(description: "Missing legacy source") }
      let identity = f.a.absoluteString + String(url.path.dropFirst(f.a.path.count))
      let id = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
      return Track(
        id: id, title: track.title, artist: track.artist, filename: track.filename,
        sourceSignature: track.sourceSignature, duration: track.duration)
    }
    try JSONEncoder().encode(legacy).write(to: LibraryStorage.index, options: .atomic)
    let old = try LibraryIndex.load()
    try check(old.unassigned.count == legacy.count, "Original array index must migrate")
    let inaccessible = try await importer.synchronize(
      [SyncSource(id: "a", url: nil)], previous: old
    ).index
    try check(
      inaccessible.tracks.count == legacy.count,
      "Unassigned legacy tracks must survive an unavailable first scan")
    let migrated = try await importer.synchronize(source, previous: inaccessible).index
    try check(
      Set(migrated.tracks.map(\.id)) == Set(legacy.map(\.id)) && migrated.unassigned.isEmpty,
      "Legacy identities must be adopted without duplicates")
    try FileManager.default.removeItem(at: f.a.appendingPathComponent("One.wav"))
    let deleted = try await importer.synchronize(source, previous: migrated).index
    try check(deleted.tracks.count == 1, "Migrated tracks must support deletion")
  }

  @MainActor static func playlistsAndFiles() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let name = "FoldertoneSyncTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else {
      throw Failure(description: "Missing test defaults")
    }
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(
      try f.a.bookmarkData(
        options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil),
      forKey: "musicFolder")
    let library = MusicLibrary(defaults: defaults)
    try check(library.playlists.count == 1, "An original folder bookmark must become a playlist")
    let folderPlayback = try library.addSources([f.b])
    try check(
      folderPlayback == nil && library.playlists.count == 2,
      "Each folder must create its own playlist, without single-file playback")
    let file = f.a.appendingPathComponent("One.wav")
    let playback = try library.addSources([file])
    try check(
      playback.map { LibraryStorage.path($0) } == LibraryStorage.path(file)
        && library.playlists.count == 2,
      "A single file must request playback without creating a playlist")
    try library.addSources([file])
    await library.refresh()
    try check(
      library.tracks.count == 3 && library.playlists.first?.trackIDs.count == 2,
      "Folder playlist must flatten its nested files without duplicates")
    let restored = MusicLibrary(defaults: defaults)
    await restored.refresh()
    try check(
      restored.playlists == library.playlists && restored.tracks == library.tracks,
      "Playlist IDs, memberships, and tracks must survive relaunch")
  }

  @MainActor static func sourceManagement() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let domain = "FoldertoneSourceTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: domain)!
    defer { defaults.removePersistentDomain(forName: domain) }
    let library = MusicLibrary(defaults: defaults)
    let technical = f.root.appendingPathComponent("File Provider Storage", isDirectory: true)
    try FileManager.default.createDirectory(at: technical, withIntermediateDirectories: true)
    try FileManager.default.copyItem(
      at: f.samples[0], to: technical.appendingPathComponent("Standalone.wav"))
    try library.addSources([f.a, f.a.appendingPathComponent("Nested"), technical])
    await library.refresh()
    let rootID = library.playlists.first { $0.name == "Music" }!.id
    let nested = library.playlists.first { $0.name == "Nested" }!
    try check(
      library.connections.last?.name == "Files", "Provider implementation names must be hidden")
    try library.renameSource(id: rootID, name: "  Evening  ")
    try library.addSources([f.a])
    await library.refresh()
    let restored = MusicLibrary(defaults: defaults)
    try check(
      restored.playlists.first { $0.id == rootID }?.name == "Evening",
      "A trimmed custom name must survive re-adding, synchronization, and relaunch")
    do {
      try library.renameSource(id: rootID, name: "  ")
      throw Failure(description: "Blank source names must be rejected")
    } catch MusicLibrary.SourceEditError.emptyName {}
    do {
      try await library.reconnectSource(id: rootID, to: f.a.appendingPathComponent("One.wav"))
      throw Failure(description: "Reconnect must reject a different source kind")
    } catch MusicLibrary.SourceEditError.wrongKind {}
    do {
      try await library.reconnectSource(id: rootID, to: f.a.appendingPathComponent("Nested"))
      throw Failure(description: "Reconnect must reject an already connected source")
    } catch MusicLibrary.SourceEditError.duplicate {}
    try await library.reconnectSource(id: rootID, to: f.b)
    try check(
      library.playlists.first { $0.id == rootID }?.name == "Evening"
        && library.playlists.first { $0.id == rootID }?.trackIDs.count == 1,
      "Reconnect must retain playlist identity and custom name while adopting the selected folder")
    let rootTracks = library.playlists.first { $0.id == rootID }!.trackIDs
    try await library.disconnectSource(id: rootID)
    try check(
      library.playlists.allSatisfy { $0.id != rootID }
        && Set(nested.trackIDs).isSubset(of: library.tracks.map(\.id))
        && Set(rootTracks).isDisjoint(with: library.tracks.map(\.id)),
      "Disconnect must remove only unshared membership and keep overlapping tracks")
    for source in library.connections { try await library.disconnectSource(id: source.id) }
    let reopened = MusicLibrary(defaults: defaults)
    try check(
      reopened.connections.isEmpty && reopened.tracks.isEmpty,
      "Disconnecting the last source must persist an empty library")
    try check(
      FileManager.default.fileExists(atPath: f.a.appendingPathComponent("One.wav").path)
        && FileManager.default.fileExists(
          atPath: f.a.appendingPathComponent("Nested/Deep/Two.wav").path)
        && FileManager.default.fileExists(atPath: f.b.appendingPathComponent("Three.wav").path),
      "Source management must never delete original files")
  }

  @MainActor static func removedSongs() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let domain = "FoldertoneRemovedTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: domain)!
    defer { defaults.removePersistentDomain(forName: domain) }
    let library = MusicLibrary(defaults: defaults)
    let three = f.b.appendingPathComponent("Three.wav")
    try library.addSources([f.a, f.b, three])
    await library.refresh()
    let music = library.playlists.first { $0.name == "Music" }!.id
    let other = library.playlists.first { $0.name == "Other music" }!.id
    let one = library.tracks.first { $0.title == "One" }!
    try library.remove(one, fromPlaylist: music)
    try check(
      library.playlists.first { $0.id == music }?.trackIDs.contains(one.id) == false
        && !library.tracks.contains { $0.id == one.id }
        && library.removedTracks(in: music).map(\.id) == [one.id],
      "A removed song must leave its playlist and All Music when no other source holds it")
    await library.refresh()
    let moved = f.a.appendingPathComponent("Nested/Uno.wav")
    try FileManager.default.moveItem(at: f.a.appendingPathComponent("One.wav"), to: moved)
    await library.refresh()
    try check(
      !library.tracks.contains { $0.title == "One" || $0.title == "Uno" },
      "Syncing, renaming and moving must not bring a removed song back")
    try FileManager.default.removeItem(at: moved)
    try FileManager.default.copyItem(at: f.samples[0], to: f.a.appendingPathComponent("Copy.wav"))
    await library.refresh()
    try check(
      !library.tracks.contains { $0.title == "Copy" },
      "A new copy of the same audio must stay removed")
    let relaunched = MusicLibrary(defaults: defaults)
    await relaunched.refresh()
    try check(
      relaunched.tracks.count == library.tracks.count
        && relaunched.removedTracks(in: music).count == 1,
      "Removed songs must survive relaunch")
    let threeTrack = library.tracks.first { $0.title == "Three" }!
    let shown = (tracks: library.tracks, playlists: library.playlists)
    try library.remove(threeTrack, fromPlaylist: other)
    try check(
      library.tracks == shown.tracks && library.playlists != shown.playlists,
      "Only the playlists tell the player's queue that a shared song left one of them")
    try check(
      library.playlists.first { $0.id == other }?.trackIDs.isEmpty == true
        && library.tracks.contains { $0.id == threeTrack.id },
      "A song another source still holds must stay in All Music")
    try library.remove(threeTrack, fromPlaylist: nil)
    try check(
      !library.tracks.contains { $0.id == threeTrack.id },
      "Removing from All Music must remove the song from every source that holds it")
    try library.addSources([three])
    try check(
      library.tracks.contains { $0.id == threeTrack.id }
        && library.playlists.first { $0.id == other }?.trackIDs.isEmpty == true,
      "Choosing a removed song's file must bring it back, but not into the folder's playlist")
    try library.addSources([f.b])
    try check(
      library.playlists.first { $0.id == other }?.trackIDs.isEmpty == true,
      "Choosing a folder again must keep its removed songs")
    await library.refresh()
    try check(
      library.status == nil && library.outcome == .complete && !library.isRefreshing,
      "A finished sync must leave nothing to say")
    await library.cleanupCache(keeping: [])
    let copy = library.removedTracks(in: music)[0]
    try check(
      FileManager.default.fileExists(atPath: copy.url.path),
      "Cache cleanup must keep the local copy of a removed song")
    try library.restore(copy, in: music)
    try check(
      library.tracks.contains { $0.id == copy.id }
        && library.playlists.first { $0.id == music }?.trackIDs.contains(copy.id) == true
        && library.removedTracks(in: music).isEmpty,
      "Restoring must return the song to its playlist and All Music")
    try check(
      FileManager.default.fileExists(atPath: f.a.appendingPathComponent("Copy.wav").path)
        && FileManager.default.fileExists(atPath: three.path),
      "Removing songs must never delete original files")
  }

  static func cacheCleanup() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let importer = FolderImporter()
    let source = [SyncSource(id: "a", url: f.a)]
    let before = try await importer.synchronize(source, previous: LibraryIndex()).index
    let one = try track("One", in: before)
    try FileManager.default.removeItem(at: f.a.appendingPathComponent("One.wav"))
    let after = try await importer.synchronize(source, previous: before).index
    let retained = Set(after.tracks.map(\.filename))
    await importer.removeUnusedCopies(keeping: retained.union([one.filename]))
    try check(
      FileManager.default.fileExists(atPath: one.url.path),
      "Protected playing audio must not be removed")
    await importer.removeUnusedCopies(keeping: retained)
    try check(
      !FileManager.default.fileExists(atPath: one.url.path),
      "Unreferenced audio must be removed from the offline cache")
    try check(
      after.tracks.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) }
        && FileManager.default.fileExists(
          atPath: f.a.appendingPathComponent("Nested/Deep/Two.wav").path),
      "Cleanup must retain current tracks and never touch source files")
  }

  /// Answers like MusicBrainz and the Cover Art Archive, and records what was asked.
  private final class CoverService: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [(data: Data, status: Int)]
    private var asked: [URL] = []
    init(_ answers: [(String, Int)]) {
      self.answers = answers.map { (Data($0.0.utf8), $0.1) }
    }
    func answer(with json: String, image: Data) {
      lock.withLock { answers += [(Data(json.utf8), 200), (image, 200)] }
    }
    var urls: [URL] { lock.withLock { asked } }
    func answer(_ url: URL) throws -> (data: Data, status: Int) {
      try lock.withLock {
        asked.append(url)
        guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
        return answers.removeFirst()
      }
    }
    var finder: CoverFinder {
      CoverFinder(interval: .zero) { url in try self.answer(url) }
    }
  }

  private static func query(_ artist: String, album: String? = nil, title: String = "Song")
    throws -> CoverQuery
  {
    let track = Track(
      id: "id", title: title, artist: artist, filename: "f", sourceSignature: "s", duration: 1,
      album: album)
    guard let query = CoverQuery(track) else { throw Failure(description: "Expected a query") }
    return query
  }

  private static func group(
    _ id: String, _ title: String, by artist: String, type: String = "Album",
    secondary: String = "", alias: String = ""
  ) -> String {
    """
    {"id":"\(id)","title":"\(title)","primary-type":"\(type)","secondary-types":[\(secondary)],
    "artist-credit":[{"name":"\(artist)","artist":{"name":"\(artist)",
    "aliases":[{"name":"\(alias)"}]}}]}
    """
  }

  static func coverMatching() async throws {
    // Asks for one album and returns the release group whose cover was downloaded.
    func chosen(_ artist: String, _ album: String, _ groups: [String]) async throws -> String? {
      let service = CoverService([
        ("{\"release-groups\":[\(groups.joined(separator: ","))]}", 200), ("image", 200),
      ])
      let image = try await service.finder.cover(for: query(artist, album: album))
      try check((image != nil) == (service.urls.count == 2), "A match must download its cover")
      return image == nil ? nil : service.urls[1].pathComponents[2]
    }
    let mutter = [
      group("single", "Mutter", by: "Rammstein", type: "Single"),
      group("album", "Mutter", by: "Rammstein"),
      group("live", "Mutter", by: "Rammstein", secondary: "\"Live\""),
    ]
    let cases: [(artist: String, album: String, groups: [String], id: String?, message: String)] = [
      (
        "Rammstein", "Mutter", mutter, "album", "An album must win over its single and live version"
      ),
      (
        "RAMMSTEIN feat. Guest", "mutter (Deluxe Edition) CD 1", mutter, "album",
        "Case, guests and edition notes must not prevent a match"
      ),
      ("Rammstein", "Mutter (Live)", mutter, nil, "A live album must not get the studio cover"),
      ("Other", "Mutter", mutter, nil, "Another artist's album must not match"),
      (
        "Kino", "Группа крови", [group("k", "Группа крови", by: "Кино", alias: "Kino")], "k",
        "An artist alias must match"
      ),
      (
        "Weezer", "Weezer",
        [group("blue", "Weezer", by: "Weezer"), group("green", "Weezer", by: "Weezer")], nil,
        "Albums sharing a name are ambiguous and must get no cover"
      ),
    ]
    for example in cases {
      let id = try await chosen(example.artist, example.album, example.groups)
      try check(id == example.id, example.message)
    }

    func release(_ group: String, _ date: String, status: String = "Official") -> String {
      "{\"status\":\"\(status)\",\"date\":\"\(date)\",\"release-group\":\(group)}"
    }
    func recordings(_ releases: [String]) -> String {
      """
      {"recordings":[{"title":"Song","artist-credit":[{"name":"A","artist":{"name":"A"}}],
      "releases":[\(releases.joined(separator: ","))]}]}
      """
    }
    let compilation = release(
      group("hits", "Hits", by: "A", secondary: "\"Compilation\""), "1990")
    let releases = [
      compilation,
      release(group("bootleg", "Boot", by: "A"), "1991", status: "Bootleg"),
      release(group("single", "Song", by: "A", type: "Single"), "1992"),
      release(group("late", "Late", by: "A"), "1999"),
      release(group("first", "First", by: "A"), "1993"),
    ]
    let compilationOnly = CoverService([(recordings([compilation]), 200), ("image", 200)])
    let hits = try await compilationOnly.finder.cover(for: query("A", title: "Song"))
    try check(hits == nil, "A compilation's cover must not stand in for the song's own release")
    // The earliest album has no cover, so the next one is used.
    let service = CoverService([(recordings(releases), 200), ("", 404), ("image", 200)])
    let image = try await service.finder.cover(for: query("A", title: "Song"))
    try check(
      image == Data("image".utf8),
      "A track without an album must get the cover of a release that has one")
    try check(
      service.urls.dropFirst().map { $0.pathComponents[2] } == ["first", "late"],
      "Studio albums must come first, the earliest leading")

    let busy = CoverService([
      ("", 503), ("{\"release-groups\":[]}", 200), ("{\"release-groups\":[]}", 200),
    ])
    let missing = try await busy.finder.cover(for: query("AC/DC + \"X\"", album: "Album"))
    try check(
      missing == nil && busy.urls.count == 3 && busy.urls[0] == busy.urls[1],
      "A request turned away by a busy server must be repeated")
    try check(
      busy.urls[0].query(percentEncoded: true)?.contains("%2B") == true
        && busy.urls[0].query(percentEncoded: false)?.contains(#"\"X\""#) == true,
      "Quotes and plus signs must reach the service intact")
    let refused = CoverService([("", 400)])
    let none = try await refused.finder.cover(for: query("A", album: "B"))
    try check(none == nil, "A refused request must count as a miss, not stop the other searches")
    let unnamed = Track(
      id: "id", title: "Song", artist: "", filename: "f", sourceSignature: "s", duration: 1)
    try check(CoverQuery(unnamed) == nil, "A track without an artist must not be searched")
  }

  @MainActor static func missingCovers() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let name = "FoldertoneCoverTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else {
      throw Failure(description: "Missing defaults")
    }
    defer { defaults.removePersistentDomain(forName: name) }
    try? FileManager.default.removeItem(at: FoundCovers.file)
    defer { try? FileManager.default.removeItem(at: FoundCovers.file) }
    let tagged = f.a.appendingPathComponent("Tagged", isDirectory: true)
    try FileManager.default.createDirectory(at: tagged, withIntermediateDirectories: true)
    let audio = try untaggedMP3()
    for title in ["First", "Second"] {
      let tag = id3(
        version: 3,
        frames: [("TIT2", title), ("TPE1", "Band"), ("TALB", "Record")].map {
          ($0.0, Data([0]) + Data($0.1.utf8))
        })
      try (tag + audio).write(to: tagged.appendingPathComponent("\(title).mp3"))
    }
    let albums = "{\"release-groups\":[\(group("g", "Record", by: "Band"))]}"
    let image = try Data(contentsOf: fixturesDirectory().appendingPathComponent("cover.png"))
    // Every attempt at the first search is turned away before the service answers.
    let service = CoverService(Array(repeating: ("", 503), count: 8))
    service.answer(with: albums, image: image)
    let library = MusicLibrary(defaults: defaults, coverFinder: service.finder)
    try library.addSources([tagged])
    await library.activate()
    defer { library.stopObserving() }
    try check(library.tracks.count == 2, "Both tagged tracks must be imported")
    try await eventually { library.tracks.allSatisfy { $0.artworkFilename != nil } }
    try check(
      library.catalog.albums[0].cover?.artworkFilename == library.tracks[0].artworkFilename
        && library.catalog.artists[0].albums == library.catalog.albums,
      "The album must show the cover as soon as it is found")
    try check(
      service.urls.count == 10 && Set(service.urls).count == 2,
      "Tracks of one album must share one search, repeated while the service is busy")
    let cover = LibraryStorage.directory.appendingPathComponent(library.tracks[0].artworkFilename!)
    await library.cleanupCache(keeping: [])
    await library.refresh()
    try check(
      FileManager.default.fileExists(atPath: cover.path)
        && library.tracks.allSatisfy { $0.artworkFilename == cover.lastPathComponent },
      "Found covers must survive cleanup and the next sync")
    try check(
      MusicLibrary(defaults: defaults).tracks.allSatisfy {
        $0.artworkFilename == cover.lastPathComponent
      }, "Found covers must survive a relaunch")
    // In the background no search pass runs, so only the cleanup can save.
    library.stopObserving()
    let source = library.connections[0].id
    let saved = try FoundCovers.load()
    try await library.disconnectSource(id: source)
    await library.cleanupCache(keeping: [])
    try check(
      try saved.filenames.count == 1 && FoundCovers.load().filenames.isEmpty
        && !FileManager.default.fileExists(atPath: cover.path),
      "Disconnecting a source must forget its covers on disk too")
    // Back to a library with a found cover.
    try library.addSources([tagged])
    service.answer(with: albums, image: image)
    await library.activate()
    try await eventually { library.tracks.allSatisfy { $0.artworkFilename != nil } }
    let again = LibraryStorage.directory.appendingPathComponent(library.tracks[0].artworkFilename!)
    let asked = service.urls.count
    library.setFindsCovers(false)
    await library.cleanupCache(keeping: [])
    try check(
      library.tracks.allSatisfy { $0.artworkFilename == nil }
        && !FileManager.default.fileExists(atPath: again.path),
      "Turning the search off must remove the covers it found")
    await library.refresh()
    // A search would start in its own task right after the sync.
    try await Task.sleep(for: .milliseconds(100))
    try check(
      service.urls.count == asked && !MusicLibrary(defaults: defaults).findsCovers,
      "The search must stay off")
  }

  /// The MP3 fixture's audio without its ID3 tag.
  private static func untaggedMP3() throws -> Data {
    let mp3 = try Data(contentsOf: fixturesDirectory().appendingPathComponent("MP3.mp3"))
    return mp3.dropFirst(10 + (6..<10).reduce(0) { $0 << 7 | Int(mp3[$1]) })
  }

  static func incompleteEnumeration() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let importer = FolderImporter()
    let sources = [SyncSource(id: "a", url: f.a)]
    let before = try await importer.synchronize(sources, previous: LibraryIndex()).index
    let locked = f.a.appendingPathComponent("Nested", isDirectory: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
    }
    let result = try await importer.synchronize(sources, previous: before)
    try check(
      result.failures > 0 && result.index.tracks == before.tracks,
      "Incomplete traversal must preserve the previous complete snapshot")
  }

  @MainActor static func eventDrivenChanges() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let name = "FoldertoneEventTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else {
      throw Failure(description: "Missing defaults")
    }
    defer { defaults.removePersistentDomain(forName: name) }
    let library = MusicLibrary(defaults: defaults)
    let original = f.a.appendingPathComponent("One.wav")
    try FileManager.default.setAttributes(
      [
        .modificationDate: Date(
          timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded(.down))
      ], ofItemAtPath: original.path)
    try library.addSources([f.a])
    await library.activate()
    defer { library.stopObserving() }
    let before = library.tracks.count
    let renamed = f.a.appendingPathComponent("Event renamed.wav")
    try coordinatedWrite(original, options: .forMoving) { url, coordinator in
      try FileManager.default.moveItem(at: url, to: renamed)
      coordinator.item(at: url, didMoveTo: renamed)
    }
    try await eventually { library.tracks.contains { $0.title == "Event renamed" } }
    try check(library.tracks.count == before, "A rename notification must not duplicate tracks")
    let previousHash = library.tracks.first { $0.title == "Event renamed" }?.contentHash
    let oldValues = try renamed.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
    guard let originalDate = oldValues.contentModificationDate else {
      throw Failure(description: "Missing file date")
    }
    try coordinatedWrite(renamed) { url, _ in
      try Data(contentsOf: f.samples[2]).write(to: url, options: .atomic)
      try FileManager.default.setAttributes(
        [.modificationDate: originalDate], ofItemAtPath: url.path)
    }
    let currentValues = try URL(fileURLWithPath: renamed.path).resourceValues(forKeys: [
      .contentModificationDateKey, .fileSizeKey,
    ])
    try check(
      currentValues.contentModificationDate == originalDate
        && currentValues.fileSize == oldValues.fileSize,
      "The overwrite fixture must preserve file size and modification date")
    try await eventually {
      library.tracks.first { $0.title == "Event renamed" }?.contentHash != previousHash
    }
    let added = f.a.appendingPathComponent("Nested/Deep/Event added.wav")
    try coordinatedWrite(added) { url, _ in
      try FileManager.default.copyItem(at: f.samples[2], to: url)
    }
    try await eventually { library.tracks.count == before + 1 }
    try coordinatedWrite(added, options: .forDeleting) { url, _ in
      try FileManager.default.removeItem(at: url)
    }
    try await eventually { library.tracks.count == before }
    library.stopObserving()
    try check(
      !NSFileCoordinator.filePresenters.contains {
        $0.presentedItemURL.map { LibraryStorage.path($0) } == LibraryStorage.path(f.a)
      }, "Background transition must unregister presenters")
    try FileManager.default.copyItem(at: f.samples[2], to: added)
    await library.activate()
    try check(
      library.tracks.count == before + 1, "Foreground activation must reconcile missed changes")
  }

  private static func coordinatedWrite(
    _ url: URL, options: NSFileCoordinator.WritingOptions = [],
    body: (URL, NSFileCoordinator) throws -> Void
  ) throws {
    let coordinator = NSFileCoordinator()
    var coordinationError: NSError?
    var operationError: Error?
    coordinator.coordinate(writingItemAt: url, options: options, error: &coordinationError) {
      coordinated in
      do { try body(coordinated, coordinator) } catch { operationError = error }
    }
    if let coordinationError { throw coordinationError }
    if let operationError { throw operationError }
  }

  @MainActor static func eventually(_ condition: () -> Bool) async throws {
    let clock = ContinuousClock()
    // Presenter delivery on a slow CI simulator took longer than 20 seconds (run 49702239956).
    let deadline = clock.now.advanced(by: .seconds(60))
    while !condition() {
      if clock.now >= deadline {
        throw Failure(description: "The expected state did not arrive in time")
      }
      try await Task.sleep(for: .milliseconds(20))
    }
  }

  private static func fixturesDirectory() throws -> URL {
    #if SYNC_STANDALONE
      return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(
        "Fixtures", isDirectory: true)
    #else
      guard let resources = Bundle(for: FoldertoneTests.self).resourceURL else {
        throw Failure(description: "Missing test bundle")
      }
      return resources.appendingPathComponent("Fixtures", isDirectory: true)
    #endif
  }

  static func formatsAndMetadata() async throws {
    let fixtures = try fixturesDirectory()
    let rawFlac = try Data(contentsOf: fixtures.appendingPathComponent("FLAC.flac"))
    let image = try FlacArtwork.embeddedImage(in: rawFlac)
    guard let image,
      let source = CGImageSourceCreateWithData(image as CFData, nil),
      let cover = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
      throw Failure(description: "FLAC PICTURE parsing must return a decodable embedded cover")
    }
    try check(
      cover.width == 32 && cover.height == 32,
      "FLAC PICTURE parsing must retain the embedded cover dimensions")
    for count in [4, 7, 9, 30] {
      do {
        _ = try FlacArtwork.embeddedImage(in: Data(rawFlac.prefix(count)))
        throw Failure(description: "Truncated FLAC metadata must be rejected")
      } catch is FlacArtwork.ParseError {}
    }
    let importer = FolderImporter()
    let result = try await importer.synchronize(
      [SyncSource(id: "formats", url: fixtures)], previous: LibraryIndex())
    try check(
      result.failures == 0 && result.index.tracks.count == 6,
      "MP3, FLAC, AAC, ALAC, WAV, and AIFF must import")
    try check(
      result.index.tracks.allSatisfy {
        $0.duration > 0 && FileManager.default.fileExists(atPath: $0.url.path)
      }, "Every codec fixture must have playable cached audio")
    for format in ["MP3", "FLAC", "AAC", "ALAC"] {
      let item = try track("Tagged " + format, in: result.index)
      try check(
        item.artist == "Fixture artist" && item.album == "Fixture album",
        "Embedded artist and album must be read for " + format)
      // Each format keeps these under names of its own.
      try check(
        item.trackNumber == 3 && item.discNumber == 2 && item.year == 1997
          && item.albumArtist == "Fixture band",
        "The number, disc, year and album artist must be read for " + format)
      try check(
        item.artworkFilename.map {
          FileManager.default.fileExists(
            atPath: LibraryStorage.directory.appendingPathComponent($0).path)
        } == true, "Embedded cover must be decoded for " + format)
    }
  }

  /// Where each format keeps a song's place on its album, and how songs form albums.
  @MainActor static func albumsAndArtists() async throws {
    let f = try Fixture()
    defer { f.cleanup() }
    let name = "FoldertoneAlbumTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: name) else {
      throw Failure(description: "Missing defaults")
    }
    defer { defaults.removePersistentDomain(forName: name) }
    let audio = try untaggedMP3()
    let root = f.root.appendingPathComponent("Albums", isDirectory: true)
    func write(_ path: String, _ frames: [(String, String)]) throws {
      let url = root.appendingPathComponent(path)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      let tag = id3(version: 3, frames: frames.map { ($0.0, Data([0]) + Data($0.1.utf8)) })
      try (tag + audio + Data(path.utf8)).write(to: url)
    }
    // Titles sort against the track numbers; 10 sorts before 2 as text.
    for (number, title) in [("1/10", "Zero"), ("2/10", "Yellow"), ("10/10", "Amber")] {
      try write(
        "Band - First/\(title).mp3",
        [
          ("TIT2", title), ("TPE1", number == "2/10" ? "Band feat. Guest" : "Band"),
          ("TALB", "First"), ("TRCK", number), ("TYER", "1997"),
        ])
    }
    // The track numbers run against the discs.
    for disc in ["1", "2"] {
      try write(
        "Band - Double/CD\(disc)/01.mp3",
        [
          ("TIT2", "Side \(3 - Int(disc)!)"), ("TPE1", "Band"), ("TALB", "Double"),
          ("TPOS", disc), ("TRCK", "\(3 - Int(disc)!)"), ("TYER", "1990"),
        ])
    }
    for artist in ["Alice", "Bob"] {
      try write(
        "Mix/\(artist).mp3", [("TIT2", artist), ("TPE1", artist), ("TALB", "Summer mix")])
      try write(
        "Tagged/\(artist).mp3",
        [("TIT2", artist), ("TPE1", artist), ("TALB", "Tribute"), ("TPE2", "The Curator")])
    }
    // The same album name by another artist is another album.
    try write("Other/first.mp3", [("TIT2", "Else"), ("TPE1", "Other"), ("TALB", "First")])
    try write("Loose/song.mp3", [("TIT2", "Alone"), ("TPE1", "Band")])
    let library = MusicLibrary(defaults: defaults)
    try library.addSources([root])
    await library.refresh()
    let catalog = library.catalog
    let albums = catalog.albums.map { "\($0.title)/\($0.artist ?? "-")/\($0.tracks.count)" }
    try check(
      Set(albums) == [
        "First/Band/3", "Double/Band/2", "Summer mix/-/2", "Tribute/The Curator/2", "First/Other/1",
      ], "Songs must form albums by album artist, folder and artist: \(albums)")
    let first = catalog.albums.first { $0.title == "First" && $0.artist == "Band" }!
    try check(
      first.tracks.map(\.title) == ["Zero", "Yellow", "Amber"] && first.year == 1997,
      "An album must follow its track numbers: \(first.tracks.map(\.title))")
    let double = catalog.albums.first { $0.title == "Double" }!
    try check(
      double.tracks.map(\.title) == ["Side 2", "Side 1"], "Discs must follow their numbers")
    guard let band = catalog.artists.first(where: { $0.name == "Band" }) else {
      throw Failure(description: "Missing artist")
    }
    try check(
      band.albums.map(\.title) == ["Double", "First"]
        && band.songsWithoutAlbum.map(\.title) == ["Alone"] && band.tracks.count == 6,
      "An artist must have their albums by year and their other songs")
    try check(
      catalog.artist(of: first.tracks[1]) == band && catalog.album(of: first.tracks[1]) == first,
      "A song with a guest must lead to its main artist")
    try check(
      catalog.artists.first { $0.name == "Alice" }?.tracks.count == 2,
      "A compilation's artist must have only their own songs to play")
    let playlist = library.playlists[0]
    try check(
      library.tracks(in: playlist).map(\.title) == [
        "Side 2", "Side 1", "Zero", "Yellow", "Amber", "Alone", "Alice", "Bob", "Else", "Alice",
        "Bob",
      ],
      "A folder playlist must play its folders in turn and albums in their order: "
        + "\(library.tracks(in: playlist).map(\.title))")
    let wave = try await FolderImporter().synchronize(
      [SyncSource(id: "wave", url: try SampleLibrary.createAlbums())], previous: LibraryIndex()
    ).index
    let anchor = try track("Anchor", in: wave)
    try check(
      anchor.trackNumber == 2 && anchor.year == 2019, "A WAV file's ID3 chunk must be read")
  }

  static func coverTints() throws {
    func cover(_ paint: (CGContext) -> Void) -> CGImage {
      let context = CGContext(
        data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      paint(context)
      return context.makeImage()!
    }
    func solid(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, share: CGFloat = 1) -> CGImage {
      cover {
        $0.setFillColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        $0.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64 * share))
      }
    }
    let covers = [
      solid(1, 0, 0), solid(0, 0.6, 0.2, share: 0.3), solid(0.1, 0.2, 0.9), solid(1, 1, 0),
      solid(1, 1, 1), solid(0, 0, 0),
    ]
    let tints = covers.compactMap { CoverTint($0) }
    try check(tints.count == covers.count, "Every cover must give a color")
    try check(
      tints[0].hue == 0 && abs(tints[1].hue - 1 / 2.7) < 0.05 && abs(tints[2].hue - 0.65) < 0.05,
      "The color must be the cover's own, even when it fills a third: \(tints.map(\.hue))")
    try check(
      tints[4].saturation == 0 && tints[5].saturation == 0, "White and black must stay gray")
    let calm = cover {
      $0.setFillColor(red: 0.25, green: 0.35, blue: 0.5, alpha: 1)
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
      $0.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
      $0.fill(CGRect(x: 0, y: 0, width: 64, height: 16))
    }
    try check(
      abs((CoverTint(calm)?.hue ?? 0) - 0.6) < 0.05,
      "A bright detail must not outweigh a calm background")
    func contrast(_ left: Double, _ right: Double) -> Double {
      (max(left, right) + 0.05) / (min(left, right) + 0.05)
    }
    for tint in tints + ["Harbor", "Tides", "Ночь"].map(CoverTint.init(name:)) {
      // The app's secondary text: the label color at 72% over the background.
      for (luminance, label) in [(0.7, 0.0), (0.035, 1.0)] {
        let back = tint.shade(luminance: luminance)
        try check(abs(back.luminance - luminance) < 0.005, "A shade must have its luminance")
        func mix(_ value: Double) -> Double { value * 0.28 + label * 0.72 }
        let text = CoverTint.RGB(red: mix(back.red), green: mix(back.green), blue: mix(back.blue))
        try check(
          contrast(text.luminance, back.luminance) >= 4.5,
          "Secondary text must stay readable on hue \(tint.hue)")
      }
    }
    try check(
      CoverTint(name: "Harbor") == CoverTint(name: "Harbor")
        && CoverTint(name: "Harbor") != CoverTint(name: "Tides"),
      "Albums without a cover must differ and keep their color")
  }

  static func tagEncodings() async throws {
    let code = TagText.encoding
    // Real titles, artists and code pages, as old taggers wrote them.
    let samples: [(String, String, String.Encoding)] = [
      ("Мне не хватает тебя", "БАСТА", .windowsCP1251),
      ("Группа крови", "Кино", code(.KOI8_R)),
      ("Червона рута", "Софія Ротару", .windowsCP1251),
      ("Συννεφιασμένη Κυριακή", "Τσιτσάνης", .windowsCP1253),
      ("ירושלים של זהב", "נעמי שמר", code(.windowsHebrew)),
      ("أنت عمري", "أم كلثوم", code(.windowsArabic)),
      ("ลาวดวงเดือน", "สุนทราภรณ์", code(.dosThai)),
      ("夜に駆ける", "YOASOBI", code(.dosJapanese)),
      ("月亮代表我的心", "邓丽君", code(.GB_18030_2000)),
      ("月亮代表我的心", "鄧麗君", code(.dosChineseTrad)),
      ("아리랑", "조용필", code(.dosKorean)),
      ("Żółta łódź", "Czesław Niemen", .windowsCP1250),
      ("Szomorú vasárnap", "Seress Rezső", .windowsCP1250),
      ("Şımarık", "Tarkan", .windowsCP1254),
      ("Ąžuolai žaliuos", "Žalvarinis", code(.windowsBalticRim)),
      ("Мне не хватает тебя", "Баста", .utf8),
    ]
    let western = [
      "Beyoncé", "Mötley Crüe", "Naïve", "Øresund", "50 € Song", "Æon", "Ü", "Crème brûlée",
      "Señorita", "Don’t Stop", "Sigur Rós", "São Paulo", "Été",
    ]
    for languages in [["en"], ["ru"], ["ja"], ["zh-Hant"], ["ko"], ["pl"]] {
      for (title, artist, encoding) in samples {
        guard let titleBytes = title.data(using: encoding),
          let artistBytes = artist.data(using: encoding)
        else { throw Failure(description: "Sample \(title) cannot be encoded") }
        try check(
          TagText.decode([titleBytes, artistBytes], languages: languages) == [title, artist],
          "\(title) must be decoded for \(languages)")
      }
      for title in western {
        guard let bytes = title.data(using: .windowsCP1252) else { continue }
        try check(
          TagText.decode([bytes, bytes], languages: languages) == [title, title]
            && TagText.repair([title], languages: languages) == [title],
          "Western text \(title) must stay unchanged for \(languages)")
      }
    }
    // Text that was misread as Latin-1 before an app stored it as Unicode.
    try check(
      TagText.repair(["Ìíå íå õâàòàåò òåáÿ", "ÁÀÑÒÀ"], languages: ["en"])
        == ["Мне не хватает тебя", "БАСТА"], "Stored Latin-1 gibberish must be repaired")
    // Text a tagger stored as the low byte of each UTF-16 code unit.
    let low = { (text: String) in Data(text.utf16.map { UInt8($0 & 0xFF) }) }
    let truncated = { (fields: [String]) in fields.map { String(decoding: low($0), as: UTF8.self) }
    }
    for fields in [
      ["Что ты сделал со мной", "Две Марии"], ["Ты и я", "Ёлка"], ["Группа крови", "КИНО"],
      ["Червона рута", "Софія"], ["Розовый фламинго", "Сплин"], ["Кое-что о любви", "БАСТА"],
      ["Песня (ремикс)", "Мумий Тролль"],
    ] {
      try check(
        TagText.repair(truncated(fields)) == fields, "Truncated UTF-16 \(fields) must be restored")
    }
    for fields in [
      ["Track 1: Intro", "AC/DC"], ["U2", "B2B (Live)"], ["ABBA", "OK Computer"],
      ["50 CENT", "MC <3"], ["DJ :)", "2:30"], ["Vol. 2", "R&B; Soul"],
    ] {
      try check(TagText.repair(fields) == fields, "ASCII text \(fields) must stay unchanged")
    }

    let cyrillic = { (text: String) in text.data(using: .windowsCP1251)! }
    // End to end: MP3 files tagged in legacy code pages import with readable text.
    let audio = try untaggedMP3()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "FoldertoneEncodings-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let japanese = code(.dosJapanese)
    try
      (id3(
        version: 3,
        frames: [
          ("TIT2", Data([0]) + cyrillic("Мне не хватает тебя")),
          ("TPE1", Data([0]) + cyrillic("БАСТА")),
          ("TALB", Data([0]) + cyrillic("Баста 4")),
        ]) + audio).write(to: root.appendingPathComponent("Cyrillic.mp3"))
    try
      (id3(
        version: 3,
        frames: [
          ("TIT2", Data([0]) + "夜に駆ける".data(using: japanese)!),
          ("TPE1", Data([0]) + Data("YOASOBI".utf8)),
          ("TALB", Data([0]) + Data("  THE BOOK \t".utf8)),
        ]) + audio).write(to: root.appendingPathComponent("Japanese.mp3"))
    let latin = "Café del Mar".data(using: .windowsCP1252)!
    try (audio + id3v1(title: latin, artist: Data("Energy 52".utf8), album: Data()))
      .write(to: root.appendingPathComponent("Western.mp3"))
    try (audio + id3v1(title: low("Розовый фламинго"), artist: low("Две Марии"), album: Data()))
      .write(to: root.appendingPathComponent("Truncated.mp3"))
    let result = try await FolderImporter().synchronize(
      [SyncSource(id: "encodings", url: root)], previous: LibraryIndex())
    try check(result.failures == 0 && result.index.tracks.count == 4, "Tagged MP3s must import")
    let russian = try track("Мне не хватает тебя", in: result.index)
    try check(
      russian.artist == "БАСТА" && russian.album == "Баста 4",
      "Windows-1251 ID3v2.3 frames must be decoded")
    try check(
      try track("夜に駆ける", in: result.index).artist == "YOASOBI",
      "Shift-JIS ID3v2.3 frames must be decoded")
    try check(
      try track("夜に駆ける", in: result.index).album == "THE BOOK",
      "Spaces around tag text must be trimmed")
    try check(
      try track("Café del Mar", in: result.index).artist == "Energy 52",
      "Western ID3v1 text must stay unchanged")
    try check(
      try track("Розовый фламинго", in: result.index).artist == "Две Марии",
      "Truncated UTF-16 ID3v1 text must be restored")
  }

  /// An ID3v2 tag with the given frames.
  private static func id3(version: UInt8, frames: [(String, Data)]) -> Data {
    func size(_ value: Int, syncsafe: Bool) -> Data {
      Data(
        (0..<4).reversed().map {
          UInt8((value >> ($0 * (syncsafe ? 7 : 8))) & (syncsafe ? 0x7F : 0xFF))
        })
    }
    var body = Data()
    for (id, content) in frames {
      body += Data(id.utf8) + size(content.count, syncsafe: version == 4) + Data([0, 0]) + content
    }
    return Data("ID3".utf8) + Data([version, 0, 0]) + size(body.count, syncsafe: true) + body
  }

  /// An ID3v1 tag, which has no encoding field at all.
  private static func id3v1(title: Data, artist: Data, album: Data) -> Data {
    let pad = { (data: Data) in
      data.prefix(30) + Data(repeating: 0, count: 30 - min(30, data.count))
    }
    return Data("TAG".utf8) + pad(title) + pad(artist) + pad(album) + Data("2000".utf8)
      + Data(repeating: 0, count: 30) + Data([0xFF])
  }

  static func playbackOrder() throws {
    let tracks = (0..<8).map {
      Track(
        id: String($0), title: "Track \($0)", artist: "Artist", filename: "unused",
        sourceSignature: "1", duration: 20)
    }
    var queue = PlaybackQueue()
    queue.begin(tracks, starting: tracks[0], shuffled: true)
    try check(
      queue.tracks.first?.id == tracks[0].id
        && Set(queue.tracks.map(\.id)) == Set(tracks.map(\.id)),
      "Shuffle must retain every track exactly once")
    var played = [tracks[0].id]
    var id = tracks[0].id
    while let next = queue.next(after: id, automatically: true, repeatMode: .off) {
      id = next.id
      played.append(id)
      try check(played.count <= tracks.count, "Shuffle without repeat must terminate")
    }
    try check(
      played.count == tracks.count && Set(played).count == tracks.count,
      "A shuffle cycle must visit each track once")
    try check(
      queue.next(after: id, automatically: true, repeatMode: .playlist)?.id == tracks[0].id,
      "Playlist repeat must restart at the beginning")
    try check(
      queue.next(after: tracks[0].id, automatically: true, repeatMode: .track)?.id == tracks[0].id,
      "Track repeat must repeat the current track")
    try check(
      queue.next(after: tracks[0].id, automatically: false, repeatMode: .track)?.id != tracks[0].id,
      "Manual next must skip a repeated track")
    queue.toggleShuffle(keeping: tracks[2].id)
    try check(
      !queue.isShuffled && queue.tracks == tracks, "Disabling shuffle must restore normal order")
    let history = Array(queue.tracks.prefix(3))
    queue.toggleShuffle(keeping: tracks[2].id)
    try check(
      Array(queue.tracks.prefix(3)) == history,
      "Enabling shuffle must preserve the playing track and history")
    let replacement =
      Array(tracks.prefix(6)) + [
        Track(
          id: "new", title: "New", artist: "Artist", filename: "unused", sourceSignature: "1",
          duration: 20)
      ]
    queue.reconcile(with: replacement)
    try check(
      Set(queue.tracks.map(\.id)) == Set(replacement.map(\.id))
        && queue.tracks.count == replacement.count,
      "A synchronized queue must adopt additions and deletions without duplicates")
  }

  static func reviewPromptGating() throws {
    let suite = "com.wiltodelta.foldertone.tests.review.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    var now = Date(timeIntervalSince1970: 1_700_000_000)
    for _ in 0..<(ReviewPrompt.threshold - 1) {
      ReviewPrompt.recordCompletedTrack(defaults: defaults, version: "1.8.3", now: now)
      try check(
        !ReviewPrompt.consumePromptIfEligible(
          defaults: defaults, version: "1.8.3", now: now, isolated: false),
        "Review prompt must wait until the threshold is reached")
    }
    ReviewPrompt.recordCompletedTrack(defaults: defaults, version: "1.8.3", now: now)
    try check(
      !ReviewPrompt.consumePromptIfEligible(
        defaults: defaults, version: "1.8.3", now: now, isolated: true),
      "Isolated UI test launches must never request a review")
    try check(
      ReviewPrompt.consumePromptIfEligible(
        defaults: defaults, version: "1.8.3", now: now, isolated: false),
      "Review prompt must fire once the threshold is met")
    try check(
      !ReviewPrompt.consumePromptIfEligible(
        defaults: defaults, version: "1.8.3", now: now, isolated: false),
      "Same version must not prompt twice")
    for _ in 0..<ReviewPrompt.threshold {
      ReviewPrompt.recordCompletedTrack(defaults: defaults, version: "1.8.3", now: now)
    }
    now = now.addingTimeInterval(30 * 24 * 60 * 60)
    try check(
      !ReviewPrompt.consumePromptIfEligible(
        defaults: defaults, version: "1.8.4", now: now, isolated: false),
      "New version inside the cooldown window must not prompt")
    now = now.addingTimeInterval(61 * 24 * 60 * 60)
    try check(
      !ReviewPrompt.consumePromptIfEligible(
        defaults: defaults, version: "1.8.4", now: now, isolated: false),
      "An update must not open with a prompt earned in an earlier version")
    for _ in 0..<ReviewPrompt.threshold {
      ReviewPrompt.recordCompletedTrack(defaults: defaults, version: "1.8.4", now: now)
    }
    try check(
      ReviewPrompt.consumePromptIfEligible(
        defaults: defaults, version: "1.8.4", now: now, isolated: false),
      "New version after the cooldown window must prompt")
  }

  private static func track(_ title: String, in index: LibraryIndex) throws -> Track {
    guard let track = index.tracks.first(where: { $0.title == title }) else {
      throw Failure(description: "Missing track: \(title)")
    }
    return track
  }
}
