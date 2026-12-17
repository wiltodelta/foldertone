import Foundation

struct Album: Identifiable, Equatable {
  let id: String
  let title: String
  /// Nil when the songs are by different artists and no album artist is tagged.
  let artist: String?
  /// By disc and track number.
  let tracks: [Track]
  let year: Int?

  init(id: String, title: String, artist: String?, tracks: [Track]) {
    self.id = id
    self.title = title
    self.artist = artist
    self.tracks = tracks
    year = tracks.compactMap(\.year).min()
  }

  var displayArtist: String { artist ?? String(localized: "Various Artists") }
  /// The song whose cover stands for the album.
  var cover: Track? { tracks.first { $0.artworkFilename != nil } ?? tracks.first }
  var duration: Double { tracks.reduce(0) { $0 + $1.duration } }
}

struct Artist: Identifiable, Equatable {
  let id: String
  let name: String
  /// Albums that are theirs or hold a song of theirs, the earliest first.
  var albums: [Album] = []
  /// Everything to play: whole albums of theirs, their songs on other albums, then the rest.
  var tracks: [Track] = []

  var songsWithoutAlbum: [Track] { tracks.filter { $0.album == nil } }
}

/// Albums and artists read from the tags of the visible songs.
struct MusicCatalog {
  private(set) var albums: [Album] = []
  private(set) var artists: [Artist] = []
  private var albumIndex: [String: Int] = [:]
  private var artistIndex: [String: Int] = [:]
  private var albumIDs: [Track.ID: String] = [:]
  private var artistIDs: [Track.ID: String] = [:]

  init() {}

  init(_ tracks: [Track]) {
    var names = Names()
    for track in tracks where !track.artist.isEmpty {
      artistIDs[track.id] = names.id(track.artist)
    }
    // Songs of one name without an album artist belong together when they share a folder, so a
    // compilation is one album, or when their folder is all by one artist, so two discs are too.
    let byName = Dictionary(grouping: tracks.filter { $0.album != nil }) { names.fold($0.album!) }
    for (name, tracks) in byName {
      var groups: [String: (artist: String?, tracks: [Track])] = [:]
      func add(_ tracks: [Track], artist: String?, key: String) {
        groups[key, default: (artist, [])].tracks += tracks
      }
      for track in tracks {
        if let artist = track.albumArtist {
          add([track], artist: names.main(artist), key: "artist\n" + names.id(artist))
        }
      }
      let untagged = Dictionary(grouping: tracks.filter { $0.albumArtist == nil }, by: \.folder)
      for (folder, tracks) in untagged {
        let artists = Set(tracks.map { names.id($0.artist) })
        if artists.count == 1 {
          add(tracks, artist: names.main(tracks[0].artist), key: "artist\n" + artists.first!)
        } else {
          add(tracks, artist: nil, key: "folder\n" + folder)
        }
      }
      for (key, group) in groups {
        let ordered = Self.albumOrder(group.tracks)
        // An untagged artist is still one album, shown with the usual placeholder.
        let artist = group.artist.map { $0.isEmpty ? String(localized: "Unknown artist") : $0 }
        let album = Album(
          id: name + "\n" + key, title: ordered[0].album!, artist: artist, tracks: ordered)
        albums.append(album)
        for track in ordered { albumIDs[track.id] = album.id }
      }
    }
    albums.sort { Self.precedes(($0.title, $0.id), ($1.title, $1.id)) }
    albumIndex = Dictionary(uniqueKeysWithValues: albums.enumerated().map { ($1.id, $0) })
    collectArtists(tracks, &names)
  }

  private mutating func collectArtists(_ tracks: [Track], _ names: inout Names) {
    var found: [String: Artist] = [:]
    func add(_ tracks: [Track], of album: Album?, to id: String, _ name: String) {
      var artist = found[id] ?? Artist(id: id, name: name)
      if let album { artist.albums.append(album) }
      artist.tracks += tracks
      found[id] = artist
    }
    let byYear = albums.sorted { ($0.year ?? .max, $0.title) < ($1.year ?? .max, $1.title) }
    for album in byYear {
      let owner = album.artist.map { names.id($0) }
      var guests: [String: [Track]] = [:]
      for track in album.tracks {
        if let id = artistIDs[track.id], id != owner { guests[id, default: []].append(track) }
      }
      if let owner, album.tracks.contains(where: { $0.albumArtist != nil || !$0.artist.isEmpty }) {
        add(album.tracks, of: album, to: owner, album.artist!)
      }
      for (id, tracks) in guests {
        add(tracks, of: album, to: id, names.main(tracks[0].artist))
      }
    }
    for track in tracks where track.album == nil {
      guard let id = artistIDs[track.id] else { continue }
      add([track], of: nil, to: id, names.main(track.artist))
    }
    artists = found.values.sorted { Self.precedes(($0.name, $0.id), ($1.name, $1.id)) }
    artistIndex = Dictionary(uniqueKeysWithValues: artists.enumerated().map { ($1.id, $0) })
  }

  /// Takes new covers without grouping a large library again for each one.
  mutating func replaceTracks(with tracks: [Track]) {
    let known = tracks.byID
    func updated(_ tracks: [Track]) -> [Track] { tracks.map { known[$0.id] ?? $0 } }
    albums = albums.map {
      Album(id: $0.id, title: $0.title, artist: $0.artist, tracks: updated($0.tracks))
    }
    for index in artists.indices {
      artists[index].tracks = updated(artists[index].tracks)
      artists[index].albums = artists[index].albums.compactMap { album($0.id) }
    }
  }

  func album(_ id: String) -> Album? { albumIndex[id].map { albums[$0] } }
  func artist(_ id: String) -> Artist? { artistIndex[id].map { artists[$0] } }
  func album(of track: Track) -> Album? { albumIDs[track.id].flatMap(album) }
  func artist(of track: Track) -> Artist? { artistIDs[track.id].flatMap(artist) }
  func artist(of album: Album) -> Artist? {
    guard let name = album.artist else { return nil }
    var names = Names()
    return artist(names.id(name))
  }

  /// A folder playlist follows its folders. One that holds a single album plays in album order;
  /// any other keeps its songs by title. Expects the library's title order.
  static func folderOrder(_ tracks: [Track]) -> [Track] {
    Dictionary(grouping: tracks, by: \.folder)
      .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
      .flatMap { _, tracks in
        let isAlbum = tracks[0].album != nil && Set(tracks.map(\.album)).count == 1
        return isAlbum ? albumOrder(tracks) : tracks
      }
  }

  private static func albumOrder(_ tracks: [Track]) -> [Track] {
    // Without numbers the file names carry the order, as "01 - Intro" does.
    tracks.map { (track: $0, file: $0.fileLabel) }.sorted { left, right in
      let leftKey = (left.track.discNumber ?? 1, left.track.trackNumber ?? .max)
      let rightKey = (right.track.discNumber ?? 1, right.track.trackNumber ?? .max)
      if leftKey != rightKey { return leftKey < rightKey }
      return precedes((left.file, left.track.id), (right.file, right.track.id))
    }
    .map(\.track)
  }

  private static func precedes(
    _ left: (name: String, id: String), _ right: (name: String, id: String)
  ) -> Bool {
    let byName = left.name.localizedStandardCompare(right.name)
    return byName == .orderedSame ? left.id < right.id : byName == .orderedAscending
  }

  /// Remembers what it worked out, since a library repeats few names many times.
  private struct Names {
    private var mains: [String: String] = [:]
    private var folded: [String: String] = [:]

    /// The artist without guests, so "Artist feat. Guest" stays on the artist's page.
    mutating func main(_ artist: String) -> String {
      if let known = mains[artist] { return known }
      let name = CoverFinder.mainArtist(artist)
      mains[artist] = name
      return name
    }
    mutating func fold(_ text: String) -> String {
      if let known = folded[text] { return known }
      let key = CoverFinder.folded(text)
      folded[text] = key
      return key
    }
    mutating func id(_ artist: String) -> String { fold(main(artist)) }
  }
}

extension Track {
  /// The folder that holds the original file.
  fileprivate var folder: String {
    sourcePath.flatMap(URL.init(string:))?.deletingLastPathComponent().path ?? ""
  }
  fileprivate var fileLabel: String {
    sourcePath.flatMap(URL.init(string:))?.lastPathComponent ?? title
  }
}
