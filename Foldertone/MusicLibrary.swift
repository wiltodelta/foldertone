import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import OSLog
import Observation
import UniformTypeIdentifiers

struct Track: Identifiable, Codable, Equatable, Sendable {
  let id: String
  let title: String
  let artist: String
  let filename: String
  let sourceSignature: String
  let duration: Double
  var sourcePath: String? = nil
  var contentHash: String? = nil
  var album: String? = nil
  var artworkFilename: String? = nil
  var metadataVersion: Int? = nil
  var albumArtist: String? = nil
  var trackNumber: Int? = nil
  var discNumber: Int? = nil
  var year: Int? = nil

  var url: URL { LibraryStorage.directory.appendingPathComponent(filename) }
  /// The artist tag, or a placeholder in the person's current language when the file has none.
  var displayArtist: String { artist.isEmpty ? String(localized: "Unknown Artist") : artist }
  /// Removal follows the audio, so a renamed, moved or copied file stays removed.
  var removalKey: String { contentHash ?? id }
  func isRemoved(by keys: Set<String>) -> Bool {
    keys.contains(id) || contentHash.map(keys.contains) == true
  }
}

extension Sequence where Element == Track {
  var byID: [Track.ID: Track] {
    Dictionary(map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
  }
}

struct LibraryIndex: Codable, Equatable, Sendable {
  var tracks: [Track] = []
  var memberships: [String: [String]] = [:]
  var unassigned: [String] = []

  static func load() throws -> LibraryIndex {
    guard FileManager.default.fileExists(atPath: LibraryStorage.index.path) else {
      return LibraryIndex()
    }
    let data = try Data(contentsOf: LibraryStorage.index)
    if let index = try? JSONDecoder().decode(LibraryIndex.self, from: data) { return index }
    let tracks = try JSONDecoder().decode([Track].self, from: data)
    return LibraryIndex(tracks: tracks, unassigned: tracks.map(\.id))
  }
}

extension Logger {
  /// The bundle identifier, so a rename touches only the build setting; the engine check runs
  /// without an app bundle and uses the shipping identifier.
  static let subsystem = Bundle.main.bundleIdentifier ?? "com.wiltodelta.foldertone"
}

enum LibraryStorage {
  /// Raising it rereads every track's tags; 2 decodes legacy code pages,
  /// 4 adds the album artist, the track and disc numbers and the year.
  static let metadataVersion = 4
  /// UI tests launch with --isolated-storage, so a run on a real iPhone keeps the owner's
  /// sources, index, local copies and selected playlist untouched.
  static let isolated: Bool = {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains("--isolated-storage")
    #else
      false
    #endif
  }()
  static let defaults: UserDefaults =
    isolated ? UserDefaults(suiteName: "\(Logger.subsystem).uitests")! : .standard
  static var directory: URL {
    URL.applicationSupportDirectory.appendingPathComponent(
      isolated ? "UITestMusic" : "Music", isDirectory: true)
  }
  static var index: URL { directory.appendingPathComponent("library.json") }
  /// Everything here can be rebuilt from originals that stay in Files, so it skips iCloud Backup.
  static func prepareDirectory() throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var url = directory
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
  }
  static func path(_ url: URL) -> String {
    url.resolvingSymlinksInPath().standardizedFileURL.absoluteString
  }
}

struct Playlist: Identifiable, Equatable {
  let id: String
  let name: String
  /// In playing order.
  let trackIDs: [String]
}

struct MusicSource: Identifiable, Hashable {
  let id: String
  let name: String
  let isFolder: Bool
  var removedCount = 0
}

struct SyncSource: Sendable {
  let id: String
  let url: URL?
}

struct ImportResult: Sendable {
  var tracks: [Track]
  var pending: Int
  var failures: Int
  var pendingURLs: [URL] = []
}

struct SyncResult: Sendable {
  let index: LibraryIndex
  let pending: Int
  let failures: Int
  var pendingURLs: [URL] = []
}

/// Where a song stands on its album, under the names each tag format gives it.
private struct AlbumNumbers {
  var track: Int?
  var disc: Int?
  var year: Int?

  static func isAlbumArtist(_ item: AVMetadataItem) -> Bool {
    ["TPE2", "TP2", "aART", "ALBUMARTIST", "ALBUM%20ARTIST"].contains(name(item))
  }

  mutating func read(_ item: AVMetadataItem) async {
    switch Self.name(item) {
    case "TRCK", "TRK", "TRACKNUMBER", "trkn": track = await Self.position(item) ?? track
    case "TPOS", "TPA", "DISCNUMBER", "disk": disc = await Self.position(item) ?? disc
    case "TDRC", "TYER", "TYE", "DATE", "YEAR", "%A9day":
      guard let text = try? await item.load(.stringValue), let value = Int(text.prefix(4)),
        (1000...9999).contains(value)
      else { return }
      year = value
    default: break
    }
  }

  /// The format's own key, still percent-encoded: iTunes keys hold a Latin-1 ©, which iOS
  /// versions decode differently.
  private static func name(_ item: AVMetadataItem) -> String? {
    item.identifier?.rawValue.split(separator: "/", maxSplits: 1).last.map(String.init)
  }

  /// "3/12", or the second big-endian word that iTunes tags hold it in.
  private static func position(_ item: AVMetadataItem) async -> Int? {
    var number: Int?
    if let text = try? await item.load(.stringValue) {
      number = Int(text.prefix { $0.isNumber })
    } else if let data = try? await item.load(.dataValue), data.count >= 4 {
      let bytes = Array(data.prefix(4))
      number = Int(bytes[2]) << 8 | Int(bytes[3])
    }
    return number.flatMap { $0 > 0 ? $0 : nil }
  }
}

actor FolderImporter {
  private let log = Logger(subsystem: Logger.subsystem, category: "Sync")
  private var isSynchronizing = false
  private var requestedDownloads: Set<String> = []
  func retryDownloads() { requestedDownloads.removeAll() }

  func synchronize(_ sources: [SyncSource], previous: LibraryIndex, forcePaths: Set<String> = [])
    async throws -> SyncResult
  {
    isSynchronizing = true
    defer { isSynchronizing = false }
    try LibraryStorage.prepareDirectory()
    var catalog = previous.tracks.byID
    var memberships = previous.memberships
    var pending = 0
    var failures = 0
    var pendingURLs: [URL] = []
    for source in sources {
      try Task.checkCancellation()
      guard let url = source.url else {
        failures += 1
        continue
      }
      do {
        let result = try await scan(
          url, existing: Array(catalog.values),
          priorIDs: Set(previous.memberships[source.id] ?? []),
          forcePaths: forcePaths
        )
        memberships[source.id] = result.tracks.map(\.id)
        for track in result.tracks { catalog[track.id] = track }
        pending += result.pending
        pendingURLs += result.pendingURLs
        failures += result.failures
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        // An unreadable root is not evidence that all its music was deleted.
        failures += 1
        log.error(
          "Source scan failed for \(url.path, privacy: .public): \(error, privacy: .public)")
      }
    }
    memberships = memberships.filter { entry in sources.contains { $0.id == entry.key } }
    let referenced = Set(memberships.values.flatMap { $0 })
    let unassigned = failures > 0 ? previous.unassigned.filter { !referenced.contains($0) } : []
    let retained = referenced.union(unassigned)
    let tracks = catalog.values.filter { retained.contains($0.id) }.sorted {
      let comparison = $0.title.localizedStandardCompare($1.title)
      return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
    }
    let index = LibraryIndex(tracks: tracks, memberships: memberships, unassigned: unassigned)
    try JSONEncoder().encode(index).write(to: LibraryStorage.index, options: .atomic)
    return SyncResult(index: index, pending: pending, failures: failures, pendingURLs: pendingURLs)
  }

  // A successful scan is an authoritative snapshot of this source, not an append-only import.
  func scan(
    _ folder: URL, existing: [Track], priorIDs: Set<String> = [], forcePaths: Set<String> = []
  ) async throws
    -> ImportResult
  {
    let scoped = folder.startAccessingSecurityScopedResource()
    defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
    let manager = FileManager.default
    let keys: Set<URLResourceKey> = [
      .isRegularFileKey, .contentModificationDateKey, .fileSizeKey,
      .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemDownloadingErrorKey,
    ]
    guard let isFolder = try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory else {
      throw CocoaError(.fileReadUnknown)
    }
    var urls: [URL] = []
    if isFolder {
      var enumerationError: Error?
      guard
        let enumerator = manager.enumerator(
          at: folder, includingPropertiesForKeys: Array(keys), options: [],
          errorHandler: { _, error in
            enumerationError = error
            return false
          })
      else { throw CocoaError(.fileReadNoPermission) }
      while let url = enumerator.nextObject() as? URL { urls.append(url) }
      if let enumerationError { throw enumerationError }
    } else {
      urls = [folder]
    }
    urls = urls.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .audio) == true }
      .sorted { $0.path < $1.path }
    let currentPaths = Set(urls.map { LibraryStorage.path($0) })
    let known = Dictionary(
      existing.compactMap { track in track.sourcePath.map { ($0, track) } },
      uniquingKeysWith: { first, _ in first })
    let legacy = existing.filter { $0.sourcePath == nil }
    var result = ImportResult(tracks: [], pending: 0, failures: 0)
    for url in urls {
      try Task.checkCancellation()
      let path = LibraryStorage.path(url)
      var old = known[path]
      if old == nil && !legacy.isEmpty {
        let pathID = digest(Data(url.standardizedFileURL.absoluteString.utf8))
        let legacyID = digest(
          Data((folder.absoluteString + String(url.path.dropFirst(folder.path.count))).utf8))
        old = legacy.first { $0.id == pathID || (isFolder && $0.id == legacyID) }
      }
      // A folder may hold audio iOS cannot decode, such as MIDI or WMA; retrying would not help.
      if isFolder && old == nil && !Self.isDecodable(url) { continue }
      do {
        let values = try url.resourceValues(forKeys: keys)
        guard let isRegularFile = values.isRegularFile else { throw CocoaError(.fileReadUnknown) }
        guard isRegularFile else { continue }
        if values.isUbiquitousItem == true,
          values.ubiquitousItemDownloadingStatus != .current,
          values.ubiquitousItemDownloadingStatus != .downloaded
        {
          if let old { result.tracks.append(old) }
          result.pendingURLs.append(url)
          if requestedDownloads.contains(path), let error = values.ubiquitousItemDownloadingError {
            throw error
          }
          if requestedDownloads.insert(path).inserted {
            try manager.startDownloadingUbiquitousItem(at: url)
          }
          result.pending += 1
          continue
        }
        requestedDownloads.remove(path)
        let signature =
          "\(values.fileSize ?? 0):\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)"
        if let old, old.sourceSignature == signature, old.contentHash != nil,
          old.metadataVersion == LibraryStorage.metadataVersion, !forcePaths.contains(path),
          manager.fileExists(atPath: old.url.path)
        {
          result.tracks.append(old)
          continue
        }
        var data: Data?
        var coordinationError: NSError?
        var readError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) {
          source in
          do { data = try Data(contentsOf: source) } catch {
            readError = error
          }
        }
        if let coordinationError { throw coordinationError }
        if let readError { throw readError }
        guard let data else { throw CocoaError(.fileReadUnknown) }
        let hash = digest(data)
        // A move inside the same tree keeps the track identity and its offline audio.
        let moved =
          old == nil
          ? existing.first { candidate in
            guard let oldPath = candidate.sourcePath else { return false }
            return priorIDs.contains(candidate.id) && candidate.contentHash == hash
              && !currentPaths.contains(oldPath)
              && !result.tracks.contains(where: { $0.id == candidate.id })
          } : nil
        let matched = old ?? moved
        let filename: String
        if let matched, matched.contentHash == hash {
          filename = matched.filename
        } else {
          filename = "\(hash).\(url.pathExtension.lowercased())"
        }
        let destination = LibraryStorage.directory.appendingPathComponent(filename)
        if !manager.fileExists(atPath: destination.path) {
          try data.write(to: destination, options: .atomic)
        }
        let asset = AVURLAsset(url: destination)
        guard try await asset.load(.isPlayable) else { throw CocoaError(.fileReadCorruptFile) }
        let duration = try await asset.load(.duration).seconds
        let metadata = try await asset.load(.metadata)
        var tagged: [String?] = [nil, nil, nil, nil]
        var numbers = AlbumNumbers()
        var artworkFilename: String?
        for item in metadata {
          let field =
            AlbumNumbers.isAlbumArtist(item)
            ? 3
            : [.commonKeyTitle, .commonKeyArtist, .commonKeyAlbumName].firstIndex {
              $0 == item.commonKey
            }
          await numbers.read(item)
          if let field, let value = try? await item.load(.stringValue),
            !value.isEmpty
          {
            tagged[field] = value
          }
          if item.commonKey == .commonKeyArtwork, let imageData = try? await item.load(.dataValue) {
            artworkFilename = saveArtwork(imageData, as: hash + "-cover.jpg")
          }
        }
        // AVFoundation reads text in an unknown code page as Latin-1, keeping every byte.
        let present = tagged.indices.filter { tagged[$0] != nil }
        let repaired = TagText.repair(present.map { tagged[$0]! })
        var text = tagged
        for (index, value) in zip(present, repaired) { text[index] = value.isEmpty ? nil : value }
        let title = text[0] ?? url.deletingPathExtension().lastPathComponent
        let artist = text[1] ?? ""
        let album = text[2]
        let albumArtist = text[3]
        if artworkFilename == nil && url.pathExtension.lowercased() == "flac" {
          do {
            if let image = try FlacArtwork.embeddedImage(in: data) {
              artworkFilename = saveArtwork(image, as: hash + "-cover.jpg")
            }
          } catch {
            log.warning(
              "FLAC artwork could not be read for \(url.path, privacy: .public): \(error, privacy: .public)"
            )
          }
        }
        result.tracks.append(
          Track(
            id: matched?.id ?? UUID().uuidString, title: title, artist: artist,
            filename: filename, sourceSignature: signature,
            duration: duration.isFinite ? duration : 0, sourcePath: path,
            contentHash: hash, album: album, artworkFilename: artworkFilename,
            metadataVersion: LibraryStorage.metadataVersion, albumArtist: albumArtist,
            trackNumber: numbers.track, discNumber: numbers.disc, year: numbers.year))
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        if let old, !result.tracks.contains(where: { $0.id == old.id }) {
          result.tracks.append(old)
        }
        result.failures += 1
        log.error("Sync failed for \(url.path, privacy: .public): \(error, privacy: .public)")
      }
    }
    result.tracks.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    return result
  }

  private static let decodableTypes = AVURLAsset.audiovisualTypes().compactMap {
    UTType($0.rawValue)
  }

  private static func isDecodable(_ url: URL) -> Bool {
    guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
    return decodableTypes.contains { type.conforms(to: $0) }
  }

  func removeUnusedCopies(keeping filenames: Set<String>) {
    guard !isSynchronizing else { return }
    do {
      for url in try FileManager.default.contentsOfDirectory(
        at: LibraryStorage.directory, includingPropertiesForKeys: [.isRegularFileKey])
      {
        guard url.lastPathComponent != LibraryStorage.index.lastPathComponent,
          !filenames.contains(url.lastPathComponent),
          try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { continue }
        try FileManager.default.removeItem(at: url)
      }
    } catch { log.error("Cache cleanup failed: \(error, privacy: .public)") }
  }

  func saveArtwork(_ data: Data, as name: String) -> String? {
    let url = LibraryStorage.directory.appendingPathComponent(name)
    if FileManager.default.fileExists(atPath: url.path) { return name }
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 768,
        ] as CFDictionary),
      let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else {
      log.warning("Artwork could not be decoded")
      return nil
    }
    CGImageDestinationAddImage(
      destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      log.warning("Artwork could not be saved")
      return nil
    }
    return name
  }

  private func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}

@MainActor @Observable
final class MusicLibrary {
  private struct SavedSource: Codable {
    let id: String
    var bookmark: Data
    var name: String? = nil
    var customName: String? = nil
    var isFolder: Bool? = nil
    /// Content hashes (track IDs for tracks without one) the user removed from this source.
    var removed: [String]? = nil
  }
  private struct Source {
    var saved: SavedSource
    var url: URL?
  }

  /// Tracks visible in All Music: indexed tracks minus songs the user removed.
  private(set) var tracks: [Track] = []
  /// The albums and artists of those tracks.
  private(set) var catalog = MusicCatalog()
  private var visibleMemberships: [String: [String]] = [:]
  private var removedMemberships: [String: Set<String>] = [:]
  private(set) var isRefreshing = false
  /// What needs attention after the last sync; nil when everything is in place.
  private(set) var status: String?
  enum SyncOutcome {
    case complete, downloading, failed
  }
  /// How the last sync ended.
  private(set) var outcome = SyncOutcome.complete
  var errorMessage: String?
  private var sources: [Source] = []
  private var index = LibraryIndex()
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let importer = FolderImporter()
  @ObservationIgnored private let log = Logger(subsystem: Logger.subsystem, category: "Library")
  @ObservationIgnored private var refreshRequested = false
  @ObservationIgnored private var observing = false
  @ObservationIgnored private var observers: [String: SourceObserver] = [:]
  @ObservationIgnored private var changeTask: Task<Void, Never>?
  @ObservationIgnored private var pendingFileURLs: [URL] = []
  @ObservationIgnored private var dirtyPaths: Set<String> = []
  /// Whether missing covers are looked up online.
  private(set) var findsCovers: Bool
  @ObservationIgnored private var covers = FoundCovers()
  @ObservationIgnored private let coverFinder: CoverFinder?
  @ObservationIgnored private var coverTask: Task<Void, Never>?
  /// A cover being saved, which cleanup must not take for an unused file.
  @ObservationIgnored private var savingCover: String?

  /// What an empty list says: the running sync, what went wrong, or how to fill the folder.
  var activity: String {
    if isRefreshing { return String(localized: "Syncing your music…") }
    return status ?? String(localized: "Add audio files anywhere in its folder.")
  }

  var sourceSummary: String? {
    guard !sources.isEmpty else { return nil }
    return sources.count == 1
      ? displayName(sources[0].saved)
      : String(localized: "\(sources.count) sources connected")
  }

  var playlists: [Playlist] {
    sources.filter { $0.saved.isFolder == true }.map { source in
      Playlist(
        id: source.saved.id, name: displayName(source.saved),
        trackIDs: visibleMemberships[source.saved.id] ?? [])
    }
  }

  var connections: [MusicSource] {
    sources.map {
      MusicSource(
        id: $0.saved.id, name: displayName($0.saved), isFolder: $0.saved.isFolder == true,
        removedCount: removedMemberships[$0.saved.id]?.count ?? 0)
    }
  }

  /// Recomputes what the library shows after the index, the sources or removed songs change.
  private func publish() {
    var visible = Set(index.unassigned)
    var memberships: [String: [String]] = [:]
    var removedIDs: [String: Set<String>] = [:]
    for source in sources {
      let id = source.saved.id
      let members = Set(index.memberships[id] ?? [])
      let keys = Set(source.saved.removed ?? [])
      let removed =
        keys.isEmpty
        ? []
        : Set(index.tracks.filter { members.contains($0.id) && $0.isRemoved(by: keys) }.map(\.id))
      let playlist = index.tracks.filter { members.contains($0.id) && !removed.contains($0.id) }
      memberships[id] = MusicCatalog.folderOrder(playlist).map(\.id)
      removedIDs[id] = removed
      visible.formUnion(playlist.map(\.id))
    }
    visibleMemberships = memberships
    removedMemberships = removedIDs
    tracks = index.tracks.filter { visible.contains($0.id) }.map(withFoundCover)
    catalog = MusicCatalog(tracks)
  }

  /// A playlist's songs in its own order.
  func tracks(in playlist: Playlist) -> [Track] {
    let known = tracks.byID
    return playlist.trackIDs.compactMap { known[$0] }
  }

  private func withFoundCover(_ track: Track) -> Track {
    guard let query = CoverQuery(track), let filename = covers.filename(for: query) else {
      return track
    }
    var track = track
    track.artworkFilename = filename
    return track
  }

  /// Turning the search off also forgets the covers it found.
  func setFindsCovers(_ enabled: Bool) {
    findsCovers = enabled
    defaults.set(enabled, forKey: "findsCovers")
    if enabled {
      findCovers()
    } else {
      stopFindingCovers()
      covers = FoundCovers()
      saveCovers()
      publish()
    }
  }

  private func saveCovers() {
    do { try covers.save() } catch {
      log.error("Saving found covers failed: \(error, privacy: .public)")
    }
  }

  private func stopFindingCovers() {
    guard let coverTask else { return }
    coverTask.cancel()
    self.coverTask = nil
    saveCovers()
  }

  /// Looks up missing covers one album at a time while the app is in the foreground.
  /// A busy service is asked again; without a connection the next refresh retries. What was
  /// found is saved when the pass ends, since rewriting the file for each album adds up.
  private func findCovers() {
    guard observing, findsCovers, coverTask == nil, let coverFinder else { return }
    coverTask = Task { [weak self] in
      while let query = self?.nextCoverQuery() {
        do {
          let image = try await coverFinder.cover(for: query)
          try Task.checkCancellation()
          await self?.record(image, for: query)
        } catch CoverFinder.SearchError.status(let status) {
          self?.log.warning("Cover search delayed: status \(status)")
        } catch {
          if !Task.isCancelled {
            self?.log.warning("Cover search stopped: \(error, privacy: .public)")
          }
          break
        }
      }
      guard !Task.isCancelled else { return }
      self?.coverTask = nil
      self?.saveCovers()
    }
  }

  private func nextCoverQuery() -> CoverQuery? {
    guard !Task.isCancelled else { return nil }
    return tracks.lazy.compactMap(CoverQuery.init).first { self.covers.needsSearch($0) }
  }

  private func record(_ image: Data?, for query: CoverQuery) async {
    let name = "\(UUID().uuidString)-found.jpg"
    savingCover = name
    defer { savingCover = nil }
    var saved: String?
    if let image { saved = await importer.saveArtwork(image, as: name) }
    guard !Task.isCancelled else { return }
    covers.record(saved, for: query)
    if saved != nil {
      tracks = tracks.map(withFoundCover)
      catalog.replaceTracks(with: tracks)
    }
  }

  private func updateSources(_ change: (inout [Source]) -> Void) throws {
    var updated = sources
    change(&updated)
    try persistSources(updated)
    sources = updated
    publish()
  }

  /// Removes a song from one folder playlist, or from every source that holds it when no
  /// playlist is given. The original file stays in Files, and the song stays removed across
  /// syncs, renames and moves until it is restored.
  func remove(_ track: Track, fromPlaylist playlistID: String?) throws {
    try updateSources { sources in
      for i in sources.indices {
        let id = sources[i].saved.id
        guard playlistID == nil || playlistID == id,
          index.memberships[id]?.contains(track.id) == true
        else { continue }
        var removed = sources[i].saved.removed ?? []
        if !removed.contains(track.removalKey) { removed.append(track.removalKey) }
        sources[i].saved.removed = removed
      }
    }
  }

  /// Songs removed from a source that are still in its folder, in library order.
  func removedTracks(in sourceID: String) -> [Track] {
    guard let removed = removedMemberships[sourceID], !removed.isEmpty else { return [] }
    return index.tracks.filter { removed.contains($0.id) }.map(withFoundCover)
  }

  func restore(_ track: Track, in sourceID: String) throws {
    try updateSources { sources in
      guard let i = sources.firstIndex(where: { $0.saved.id == sourceID }) else { return }
      sources[i].saved.removed?.removeAll { track.isRemoved(by: [$0]) }
    }
  }

  private func displayName(_ saved: SavedSource) -> String {
    saved.customName ?? Self.friendlyName(saved.name ?? String(localized: "Music Folder"))
  }

  private static func friendlyName(_ name: String) -> String {
    name == "File Provider Storage"
      ? String(localized: "Files", comment: "The name of the iOS Files app") : name
  }

  private static func sourceName(_ url: URL) -> String {
    let name =
      (try? url.resourceValues(forKeys: [.localizedNameKey]).localizedName)
      ?? url.lastPathComponent
    return friendlyName(name)
  }

  enum SourceEditError: LocalizedError {
    case busy, wrongKind, duplicate, emptyName
    var errorDescription: String? {
      switch self {
      case .busy: String(localized: "Wait for syncing to finish, then try again.")
      case .wrongKind:
        String(
          localized: "Choose a folder for a folder playlist, or an audio file for a file source.")
      case .duplicate:
        String(
          localized: "That source is already connected. Choose its existing playlist instead.")
      case .emptyName: String(localized: "Enter a name for this source.")
      }
    }
  }

  func renameSource(id: String, name: String) throws {
    guard !isRefreshing else { throw SourceEditError.busy }
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw SourceEditError.emptyName }
    var updated = sources
    guard let i = updated.firstIndex(where: { $0.saved.id == id }) else { return }
    updated[i].saved.customName = name
    try persistSources(updated)
    sources = updated
  }

  func reconnectSource(id: String, to url: URL) async throws {
    guard !isRefreshing else { throw SourceEditError.busy }
    guard let i = sources.firstIndex(where: { $0.saved.id == id }) else { return }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let isFolder = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
    guard isFolder == (sources[i].saved.isFolder == true) else { throw SourceEditError.wrongKind }
    guard
      !sources.contains(where: {
        $0.saved.id != id && $0.url.map(LibraryStorage.path) == LibraryStorage.path(url)
      })
    else { throw SourceEditError.duplicate }
    var updated = sources
    updated[i].saved.bookmark = try url.bookmarkData(
      options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    updated[i].saved.name = Self.sourceName(url)
    updated[i].url = url
    try persistSources(updated)
    sources = updated
    pendingFileURLs = []
    if observing { rebuildObservers() }
    await refresh()
  }

  func disconnectSource(id: String) async throws {
    guard !isRefreshing else { throw SourceEditError.busy }
    let updated = sources.filter { $0.saved.id != id }
    try persistSources(updated)
    sources = updated
    pendingFileURLs = []
    if observing { rebuildObservers() }
    await refresh()
  }

  /// Without a finder, as in tests, nothing is looked up online.
  init(defaults: UserDefaults = .standard, coverFinder: CoverFinder? = nil) {
    self.defaults = defaults
    self.coverFinder = coverFinder
    findsCovers = defaults.object(forKey: "findsCovers") as? Bool ?? true
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--empty-library") { return }
    #endif
    do {
      index = try LibraryIndex.load()
    } catch {
      errorMessage = String(
        localized: "The saved library could not be read. Add its sources again to resync it.")
    }
    do { covers = try FoundCovers.load() } catch {
      log.error("Reading found covers failed: \(error, privacy: .public)")
    }
    let saved: [SavedSource]
    if let data = defaults.data(forKey: "musicConnections") {
      do { saved = try JSONDecoder().decode([SavedSource].self, from: data) } catch {
        errorMessage = String(
          localized: "Saved sources could not be read. Add your files or folders again.")
        saved = []
      }
    } else {
      let bookmarks =
        defaults.array(forKey: "musicSources") as? [Data]
        ?? defaults.data(forKey: "musicFolder").map { [$0] } ?? []
      saved = bookmarks.map { SavedSource(id: UUID().uuidString, bookmark: $0) }
    }
    sources = saved.map { Source(saved: $0, url: nil) }
    resolveSources()
    publish()
  }

  func connect(_ url: URL) throws { try addSources([url]) }

  @discardableResult
  func addSources(_ urls: [URL]) throws -> URL? {
    var singleFile: URL?
    var updated = sources
    for url in urls {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let bookmark = try url.bookmarkData(
        options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
      let existing = updated.first {
        $0.url.map { LibraryStorage.path($0) } == LibraryStorage.path(url)
      }
      guard let isFolder = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory else {
        throw CocoaError(.fileReadUnknown)
      }
      // Choosing a removed song itself asks for it back; a folder keeps its removed songs.
      let saved = SavedSource(
        id: existing?.saved.id ?? UUID().uuidString, bookmark: bookmark,
        name: Self.sourceName(url), customName: existing?.saved.customName, isFolder: isFolder,
        removed: isFolder ? existing?.saved.removed : nil)
      updated.removeAll { $0.saved.id == saved.id }
      updated.append(Source(saved: saved, url: url))
      if urls.count == 1 && saved.isFolder == false { singleFile = url }
    }
    try updateSources { $0 = updated }
    if observing { rebuildObservers() }
    errorMessage = nil
    return singleFile
  }

  func refresh(retryDownloads: Bool = true) async {
    guard !sources.isEmpty || !index.tracks.isEmpty else { return }
    if isRefreshing {
      refreshRequested = true
      return
    }
    isRefreshing = true
    defer { isRefreshing = false }
    if retryDownloads { await importer.retryDownloads() }
    repeat {
      refreshRequested = false
      resolveSources()
      let forced = dirtyPaths
      dirtyPaths.removeAll()
      do {
        let result = try await importer.synchronize(
          sources.map { SyncSource(id: $0.saved.id, url: $0.url) }, previous: index,
          forcePaths: forced)
        // Most refreshes find nothing new, and a large library takes time to group.
        if result.index != index {
          index = result.index
          publish()
        }
        pendingFileURLs = result.pendingURLs
        if observing { rebuildObservers() }
        if result.failures > 0 {
          outcome = .failed
          status = String(localized: "Some music is unavailable. Pull to retry.")
        } else if result.pending > 0 {
          outcome = .downloading
          status = String(localized: "Downloading \(result.pending) files…")
        } else {
          outcome = .complete
          status = nil
        }
      } catch is CancellationError {
        dirtyPaths.formUnion(forced)
        return
      } catch {
        dirtyPaths.formUnion(forced)
        outcome = .failed
        status = String(localized: "Sync could not be saved. Pull to retry.")
        log.error("Sync failed: \(error, privacy: .public)")
      }
    } while refreshRequested && !Task.isCancelled
    findCovers()
  }

  func activate() async {
    observing = true
    resolveSources()
    rebuildObservers()
    await refresh()
  }

  func stopObserving() {
    observing = false
    refreshRequested = false
    changeTask?.cancel()
    changeTask = nil
    stopFindingCovers()
    for observer in observers.values { observer.stop() }
    observers.removeAll()
  }

  private func rebuildObservers() {
    var expected = Dictionary(
      sources.compactMap { source in
        source.url.map { (source.saved.id, $0) }
      }, uniquingKeysWith: { _, last in last })
    for url in pendingFileURLs { expected["pending:" + LibraryStorage.path(url)] = url }
    for (id, observer) in observers {
      if expected[id].map({ LibraryStorage.path($0) })
        != observer.presentedItemURL.map({ LibraryStorage.path($0) })
      {
        observer.stop()
        observers.removeValue(forKey: id)
      }
    }
    for (id, url) in expected where observers[id] == nil {
      let observer = SourceObserver(url: url) { [weak self] change in
        Task { @MainActor in
          guard let self, self.observing else { return }
          switch change {
          case .moved(let url): self.sourceMoved(id: id, to: url)
          case .content(let url): self.dirtyPaths.insert(LibraryStorage.path(url))
          }
          self.scheduleRefresh()
        }
      }
      observers[id] = observer
      observer.start()
    }
  }

  private func sourceMoved(id: String, to url: URL) {
    guard let i = sources.firstIndex(where: { $0.saved.id == id }) else { return }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    do {
      sources[i].saved.bookmark = try url.bookmarkData(
        options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
      sources[i].saved.name = Self.sourceName(url)
      sources[i].url = url
      try persistSources(sources)
    } catch { log.error("Updating a moved source failed: \(error, privacy: .public)") }
  }

  private func scheduleRefresh() {
    changeTask?.cancel()
    changeTask = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      guard let self, self.observing else { return }
      self.changeTask = nil
      await self.refresh(retryDownloads: false)
    }
  }

  func cleanupCache(keeping filenames: Set<String>) async {
    guard !isRefreshing else { return }
    // Saved at once: the images of forgotten covers are deleted below.
    if covers.prune(to: index.tracks) { saveCovers() }
    // Removed songs keep their copies so restoring them plays without another import.
    var kept = filenames.union(index.tracks.map(\.filename))
    kept.formUnion(index.tracks.compactMap(\.artworkFilename))
    kept.formUnion(covers.filenames)
    kept.insert(FoundCovers.file.lastPathComponent)
    if let savingCover { kept.insert(savingCover) }
    await importer.removeUnusedCopies(keeping: kept)
  }

  private func resolveSources() {
    for i in sources.indices {
      do {
        var stale = false
        let url = try URL(
          resolvingBookmarkData: sources[i].saved.bookmark, options: [], bookmarkDataIsStale: &stale
        )
        sources[i].url = url
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        sources[i].saved.name = Self.sourceName(url)
        if let isFolder = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory {
          sources[i].saved.isFolder = isFolder
        }
        if stale {
          sources[i].saved.bookmark = try url.bookmarkData(
            options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
      } catch {
        log.error("Restoring a source failed: \(error, privacy: .public)")
      }
    }
    do { try persistSources(sources) } catch {
      log.error("Saving source bookmarks failed: \(error, privacy: .public)")
    }
  }

  deinit {
    changeTask?.cancel()
    coverTask?.cancel()
    for observer in observers.values { observer.stop() }
  }

  private func persistSources(_ sources: [Source]) throws {
    defaults.set(try JSONEncoder().encode(sources.map(\.saved)), forKey: "musicConnections")
  }
}

// AVFoundation exposes Vorbis text tags but may omit the FLAC PICTURE block.
// RFC 9639, sections 8.1 and 8.8. All offsets are bounded before reading.
enum FlacArtwork {
  enum ParseError: Error { case malformed }

  static func embeddedImage(in data: Data) throws -> Data? {
    guard data.starts(with: Data("fLaC".utf8)) else { return nil }
    var offset = 4
    var fallback: Data?
    while offset < data.count {
      guard data.count - offset >= 4 else { throw ParseError.malformed }
      let last = data[offset] & 0x80 != 0
      let type = data[offset] & 0x7f
      let length = Int(data[offset + 1]) << 16 | Int(data[offset + 2]) << 8 | Int(data[offset + 3])
      offset += 4
      guard length <= data.count - offset else { throw ParseError.malformed }
      if type == 6 {
        var reader = Reader(data: data, offset: offset, end: offset + length)
        let pictureType = try reader.integer()
        let mimeLength = try reader.integer()
        let mime = try reader.bytes(mimeLength)
        let descriptionLength = try reader.integer()
        try reader.skip(descriptionLength)
        try reader.skip(16)  // Width, height, depth, and palette size.
        let imageLength = try reader.integer()
        let image = try reader.bytes(imageLength)
        if String(data: mime, encoding: .utf8) != "-->" && !image.isEmpty {
          if pictureType == 3 { return image }
          if fallback == nil { fallback = image }
        }
      }
      if last { return fallback }
      offset += length
    }
    throw ParseError.malformed
  }

  private struct Reader {
    let data: Data
    var offset: Int
    let end: Int
    mutating func integer() throws -> Int {
      guard end - offset >= 4 else { throw ParseError.malformed }
      let result =
        Int(data[offset]) << 24 | Int(data[offset + 1]) << 16
        | Int(data[offset + 2]) << 8 | Int(data[offset + 3])
      offset += 4
      return result
    }
    mutating func skip(_ count: Int) throws {
      guard count >= 0 && count <= end - offset else { throw ParseError.malformed }
      offset += count
    }
    mutating func bytes(_ count: Int) throws -> Data {
      let start = offset
      try skip(count)
      return data.subdata(in: start..<offset)
    }
  }
}
