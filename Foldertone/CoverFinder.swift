import Foundation
import OSLog

/// What identifies a missing cover: artist and album, or artist and title without an album tag.
struct CoverQuery: Sendable {
  let artist: String
  let album: String?
  let title: String

  /// Nil when the track has its own cover, or no artist to search by.
  init?(_ track: Track) {
    guard track.artworkFilename == nil, !track.artist.isEmpty else { return nil }
    artist = track.artist
    album = track.album
    title = album == nil ? track.title : ""
  }

  /// Tracks of one album share a key, so they share one search.
  var key: String { [artist, album ?? "", title].joined(separator: "\n") }
}

/// What earlier searches found, by query key. Tracks in the index keep only embedded covers.
struct FoundCovers: Codable {
  private enum Entry: Codable {
    case found(filename: String)
    case missed(Date)
  }
  private var entries: [String: Entry] = [:]

  static var file: URL { LibraryStorage.directory.appendingPathComponent("covers.json") }

  static func load() throws -> FoundCovers {
    guard FileManager.default.fileExists(atPath: file.path) else { return FoundCovers() }
    return try JSONDecoder().decode(FoundCovers.self, from: Data(contentsOf: file))
  }

  func save() throws {
    try LibraryStorage.prepareDirectory()
    try JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
  }

  var filenames: [String] { entries.values.compactMap(Self.filename) }

  func filename(for query: CoverQuery) -> String? { entries[query.key].flatMap(Self.filename) }

  func needsSearch(_ query: CoverQuery) -> Bool {
    switch entries[query.key] {
    case nil: true
    case .found: false
    // Volunteers keep adding covers, so a miss is worth another look after a month.
    case .missed(let date): Date.now.timeIntervalSince(date) > 30 * 24 * 60 * 60
    }
  }

  /// Without a filename the search counts as a miss.
  mutating func record(_ filename: String?, for query: CoverQuery) {
    entries[query.key] = filename.map { .found(filename: $0) } ?? .missed(.now)
  }

  /// Forgets searches that none of these tracks need any more; true when there were some.
  mutating func prune(to tracks: [Track]) -> Bool {
    guard !entries.isEmpty else { return false }
    let count = entries.count
    let wanted = Set(tracks.compactMap { CoverQuery($0)?.key })
    entries = entries.filter { wanted.contains($0.key) }
    return entries.count < count
  }

  private static func filename(_ entry: Entry) -> String? {
    if case .found(let filename) = entry { filename } else { nil }
  }
}

/// Finds an album with MusicBrainz and downloads its front cover from the Cover Art Archive.
/// A wrong cover is worse than none, so names must match and an ambiguous album is skipped.
actor CoverFinder {
  typealias Fetch = @Sendable (URL) async throws -> (data: Data, status: Int)
  enum SearchError: Error { case status(Int) }

  private let log = Logger(subsystem: Logger.subsystem, category: "Covers")
  private let fetch: Fetch
  private let interval: Duration
  private var nextSearch = ContinuousClock.now

  /// MusicBrainz allows one request a second.
  init(interval: Duration = .milliseconds(1100), fetch: @escaping Fetch = CoverFinder.online) {
    self.interval = interval
    self.fetch = fetch
  }

  private static let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.allowsConstrainedNetworkAccess = false  // Low Data Mode.
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    configuration.httpAdditionalHeaders = [
      // MusicBrainz requires an application name and a contact.
      "User-Agent":
        "Foldertone/\(version) (https://wiltodelta.com/projects/foldertone/support/)"
    ]
    return URLSession(configuration: configuration)
  }()

  static let online: Fetch = { url in
    let (data, response) = try await session.data(from: url)
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
  }

  /// The cover image, or nil when there is no confident match. Throws when the service could
  /// not answer; after a status error the next search first waits for a minute.
  func cover(for query: CoverQuery) async throws -> Data? {
    do { return try await frontCover(for: query) } catch SearchError.status(400) {
      return nil  // Repeating a request the service calls invalid would block every later search.
    } catch let error as SearchError {
      nextSearch = .now + interval * 60
      throw error
    }
  }

  private func frontCover(for query: CoverQuery) async throws -> Data? {
    for id in try await releaseGroups(for: query) {
      let url = URL(string: "https://coverartarchive.org/release-group/\(id)/front-500")!
      let (data, status) = try await request(url)
      switch status {
      case 200: return data
      case 404: continue
      default: throw SearchError.status(status)
      }
    }
    return nil
  }

  private func releaseGroups(for query: CoverQuery) async throws -> [String] {
    let artist = Self.mainArtist(query.artist)
    if let album = query.album {
      let name = Self.withoutEdition(album)
      let byName = "releasegroup:\(Self.phrase(name))"
      var found: ReleaseGroups = try await search(
        "release-group", "artist:\(Self.phrase(artist)) AND \(byName)")
      if found.groups.isEmpty {
        // The artist field ignores aliases, such as Kino for Кино, but the answer lists them.
        found = try await search("release-group", byName)
      }
      return Self.albumMatch(found.groups, artist: artist, album: name).map { [$0] } ?? []
    }
    let title = Self.withoutEdition(Self.mainArtist(query.title))
    let found: Recordings = try await search(
      "recording", "artist:\(Self.phrase(artist)) AND recording:\(Self.phrase(title))")
    return Self.trackMatches(found.recordings, artist: artist, title: title)
  }

  private func search<Result: Decodable>(_ entity: String, _ query: String) async throws -> Result {
    var components = URLComponents(string: "https://musicbrainz.org/ws/2/\(entity)")!
    components.queryItems = [
      URLQueryItem(name: "query", value: query), URLQueryItem(name: "fmt", value: "json"),
      URLQueryItem(name: "limit", value: "100"),
    ]
    // URLComponents leaves "+" alone, and the server would read it as a space.
    components.percentEncodedQuery = components.percentEncodedQuery?
      .replacingOccurrences(of: "+", with: "%2B")
    var attempt = 1
    while true {
      let slot = max(nextSearch, .now)
      nextSearch = slot + interval
      try await Task.sleep(until: slot, clock: .continuous)
      let (data, status) = try await request(components.url!)
      if status == 200 { return try JSONDecoder().decode(Result.self, from: data) }
      // A busy MusicBrainz turns away up to half of all searches and asks to retry in a second.
      guard status == 503, attempt < 8 else { throw SearchError.status(status) }
      nextSearch = .now + interval * attempt
      attempt += 1
    }
  }

  private func request(_ url: URL) async throws -> (data: Data, status: Int) {
    log.info("GET \(url, privacy: .public)")
    do {
      let (data, status) = try await fetch(url)
      let body = String(data: data, encoding: .utf8) ?? "\(data.count) bytes"
      if status == 200 || status == 404 {
        log.info("\(status) \(url, privacy: .public): \(body, privacy: .public)")
      } else {
        log.warning("\(status) \(url, privacy: .public): \(body, privacy: .public)")
      }
      return (data, status)
    } catch {
      log.warning("GET \(url, privacy: .public) failed: \(error, privacy: .public)")
      throw error
    }
  }
}

// MARK: - Matching

extension CoverFinder {
  struct ReleaseGroups: Decodable {
    let groups: [ReleaseGroup]
    enum CodingKeys: String, CodingKey { case groups = "release-groups" }
  }

  struct ReleaseGroup: Decodable {
    let id: String
    let title: String?
    let primaryType: String?
    let secondaryTypes: [String]?
    let credit: [Credit]?
    enum CodingKeys: String, CodingKey {
      case id, title
      case primaryType = "primary-type"
      case secondaryTypes = "secondary-types"
      case credit = "artist-credit"
    }

    /// Studio albums first, then EPs and singles; live albums and compilations last.
    var rank: Int {
      let type = ["Album", "EP", "Single"].firstIndex(of: primaryType ?? "") ?? 3
      return isStudio ? type : type + 4
    }
    var isStudio: Bool { (secondaryTypes ?? []).allSatisfy { $0 == "Soundtrack" } }
  }

  struct Recordings: Decodable { let recordings: [Recording] }

  struct Recording: Decodable {
    let title: String
    let credit: [Credit]?
    let releases: [Release]?
    enum CodingKeys: String, CodingKey {
      case title, releases
      case credit = "artist-credit"
    }
  }

  struct Release: Decodable {
    let status: String?
    let date: String?
    let credit: [Credit]?
    let group: ReleaseGroup
    enum CodingKeys: String, CodingKey {
      case status, date
      case credit = "artist-credit"
      case group = "release-group"
    }
  }

  struct Credit: Decodable {
    struct Artist: Decodable {
      struct Alias: Decodable { let name: String }
      let name: String
      let aliases: [Alias]?
    }
    let name: String?
    let joinphrase: String?
    let artist: Artist
  }

  static func albumMatch(_ groups: [ReleaseGroup], artist: String, album: String) -> String? {
    let matches = groups.filter {
      same(withoutEdition($0.title ?? ""), album) && credited($0.credit, artist)
    }
    guard let best = matches.map(\.rank).min() else { return nil }
    let candidates = matches.filter { $0.rank == best }
    // Several albums can share a name, as Weezer's do; the tags cannot tell them apart.
    return candidates.count == 1 ? candidates[0].id : nil
  }

  /// Up to three studio releases by the artist that hold the song, the likeliest first.
  static func trackMatches(_ recordings: [Recording], artist: String, title: String) -> [String] {
    // Separate typed steps: one chain took the compiler too long on CI (run 49697934391).
    let matches = recordings.filter {
      same(withoutEdition($0.title), title) && credited($0.credit, artist)
    }
    let official: [Release] = matches.flatMap { $0.releases ?? [] }.filter {
      $0.group.isStudio && ($0.status ?? "Official") == "Official"
        && ($0.credit == nil || credited($0.credit, artist))
    }
    let releases = official.sorted { (left: Release, right: Release) -> Bool in
      if left.group.rank != right.group.rank { return left.group.rank < right.group.rank }
      return (left.date ?? "9999") < (right.date ?? "9999")
    }
    var ids: [String] = []
    for release in releases where !ids.contains(release.group.id) { ids.append(release.group.id) }
    return Array(ids.prefix(3))
  }

  private static func credited(_ credit: [Credit]?, _ artist: String) -> Bool {
    guard let credit else { return false }
    let whole = credit.map { ($0.name ?? $0.artist.name) + ($0.joinphrase ?? "") }.joined()
    let names = credit.flatMap { (credit: Credit) -> [String] in
      let aliases: [String] = (credit.artist.aliases ?? []).map(\.name)
      return [credit.name ?? "", credit.artist.name] + aliases
    }
    return same(whole, artist) || names.contains { same($0, artist) }
  }

  static func same(_ left: String, _ right: String) -> Bool {
    let left = folded(left)
    return !left.isEmpty && left == folded(right)
  }

  /// Letters and digits without case, accents or width; names made only of symbols stay whole.
  private static func folded(_ text: String) -> String {
    let text = text.precomposedStringWithCompatibilityMapping.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    let letters = text.filter { $0.isLetter || $0.isNumber }
    return letters.isEmpty ? text.filter { !$0.isWhitespace } : letters
  }

  /// "Artist feat. Guest" is searched as "Artist".
  static func mainArtist(_ text: String) -> String {
    trimming(text, #"(?i)\s+[(\[]?(feat\.?|ft\.?|featuring)\s.*$"#)
  }

  /// Drops what a store or a ripper adds to a name, but keeps "(Live)" or "(Remixes)", which
  /// name a different release.
  static func withoutEdition(_ text: String) -> String {
    let edition =
      #"(?i)\s*[(\[][^()\[\]]*\b(deluxe|edition|remaster(ed)?|expanded|anniversary|bonus|explicit|reissue|(cd|dis[ck])\s*\d+)\b[^()\[\]]*[)\]]\s*$"#
    let disc = #"(?i)[\s,:-]+(cd|dis[ck])\s*\d+\s*$"#
    return trimming(trimming(text, disc), edition)
  }

  private static func trimming(_ text: String, _ pattern: String) -> String {
    let result = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespaces)
    return result.isEmpty ? text : result
  }

  static func phrase(_ text: String) -> String {
    let escaped = text.replacingOccurrences(of: #"\"#, with: #"\\"#)
      .replacingOccurrences(of: "\"", with: "\\\"")
    return "\"\(escaped)\""
  }
}
