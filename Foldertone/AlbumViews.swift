import SwiftUI

/// Where the library leads besides its songs.
enum LibraryRoute: Hashable {
  case albums
  case album(String)
  case artist(String)
}

/// Opens an album or an artist from anywhere below the library.
struct LibraryLinks: ViewModifier {
  let library: MusicLibrary
  let player: MusicPlayer
  let showPlayer: () -> Void
  let open: (LibraryRoute) -> Void

  func body(content: Content) -> some View {
    content.navigationDestination(for: LibraryRoute.self) { route in
      Group {
        switch route {
        case .albums: AlbumsView(library: library, open: open)
        case .album(let id): AlbumView(library: library, player: player, id: id, open: open)
        case .artist(let id): ArtistView(library: library, player: player, id: id, open: open)
        }
      }
      .miniPlayer(player, show: showPlayer)
    }
  }
}

/// A tappable song that plays within the list it is shown in.
struct SongButton: View {
  let library: MusicLibrary
  let player: MusicPlayer
  let track: Track
  let tracks: [Track]
  var context = PlaybackContext.selection
  /// The playlist that Remove hides the song from; nil means every source.
  var playlistID: String? = nil
  /// The album whose page shows the song; its rows carry numbers instead of covers.
  var album: Album? = nil
  let open: (LibraryRoute) -> Void

  var body: some View {
    let isCurrent = player.current?.id == track.id
    Button {
      // Tapping the current song pauses or resumes it rather than starting it again.
      if isCurrent {
        player.toggle()
      } else {
        player.play(track, in: tracks, context: context)
      }
    } label: {
      TrackRow(
        track: track, playback: isCurrent ? (player.isPlaying ? .playing : .paused) : nil,
        album: album
      )
      .padding(.vertical, 11).contentShape(.rect)
    }
    .buttonStyle(.plain).accessibilityIdentifier("track-\(track.title)")
    .contextMenu {
      if isCurrent {
        Button("Play from Beginning", systemImage: "backward.end") { player.restart() }
      }
      if album == nil, let album = library.catalog.album(of: track) {
        Button("Go to Album", systemImage: "square.stack") { open(.album(album.id)) }
      }
      if let artist = library.catalog.artist(of: track) {
        Button("Go to Artist", systemImage: "music.microphone") { open(.artist(artist.id)) }
      }
      Button(
        playlistID == nil ? "Remove from Library" : "Remove from Playlist",
        systemImage: "minus.circle", role: .destructive, action: remove
      )
      // The library's accent tint would otherwise recolor destructive actions.
      .tint(.red)
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
      Button("Remove", systemImage: "minus.circle", role: .destructive, action: remove).tint(.red)
    }
  }

  /// Hides a song from the selected playlist, or from every source in All Music.
  private func remove() {
    do { try library.remove(track, fromPlaylist: playlistID) } catch {
      library.errorMessage = error.localizedDescription
    }
  }
}

/// An album's cover with its name, as a shelf or a grid shows it.
struct AlbumTile: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let album: Album
  /// On an artist's page the year says more than the artist.
  var showsYear = false

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      TrackArtwork(track: album.cover, size: .tile).aspectRatio(1, contentMode: .fit)
        .padding(.bottom, 6)
      Text(album.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
      Text(showsYear ? album.year.map { String($0) } ?? "" : album.displayArtist)
        .font(.caption).foregroundStyle(Palette.secondaryText)
    }
    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
    .multilineTextAlignment(.leading)
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }
}

/// A button rather than a navigation link: a List row would merge the links inside it.
struct AlbumLink: View {
  let album: Album
  var showsYear = false
  let open: (LibraryRoute) -> Void

  var body: some View {
    Button {
      open(.album(album.id))
    } label: {
      AlbumTile(album: album, showsYear: showsYear)
    }
    .buttonStyle(.plain).accessibilityIdentifier("album-\(album.title)")
  }
}

/// Albums side by side above the songs, reaching both edges of the screen.
struct AlbumShelf: View {
  @ScaledMetric(relativeTo: .subheadline) private var width = 136
  @Environment(\.pageMargin) private var pageMargin
  @State private var shelfWidth: CGFloat = 0
  let albums: [Album]
  let open: (LibraryRoute) -> Void

  var body: some View {
    ScrollView(.horizontal) {
      LazyHStack(alignment: .top, spacing: 14) {
        ForEach(albums) { AlbumLink(album: $0, open: open).frame(width: min(width, 220)) }
      }
      .scrollTargetLayout()
    }
    // Starts the first cover where `libraryRow` starts the rows.
    .contentMargins(
      .horizontal, max(pageMargin, (shelfWidth - pageWidth) / 2), for: .scrollContent
    )
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      shelfWidth = $0
    }
    .scrollTargetBehavior(.viewAligned)
    .scrollIndicators(.hidden)
  }
}

struct AlbumGrid: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let albums: [Album]
  var showsYears = false
  let open: (LibraryRoute) -> Void

  var body: some View {
    LazyVGrid(
      columns: [
        GridItem(
          .adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 240 : 148), spacing: 16,
          alignment: .top)
      ], spacing: 20
    ) {
      ForEach(albums) { AlbumLink(album: $0, showsYear: showsYears, open: open) }
    }
  }
}

private struct AlbumsView: View {
  let library: MusicLibrary
  let open: (LibraryRoute) -> Void

  var body: some View {
    ScrollView {
      AlbumGrid(albums: library.catalog.albums, open: open).pageMargins()
        .padding(.top, 8)
    }
    .contentMargins(.bottom, 28, for: .scrollContent)
    .background(Palette.background)
    .navigationTitle("Albums").navigationBarTitleDisplayMode(.large)
  }
}

struct PlayAllButton: View {
  let player: MusicPlayer
  let tracks: [Track]
  var context = PlaybackContext.selection

  var body: some View {
    Button {
      player.playAll(tracks, context: context)
    } label: {
      // Inside a List a label defaults to its title alone; keep the play glyph.
      Label("Play All", systemImage: "play.fill").labelStyle(.titleAndIcon)
        .frame(maxWidth: .infinity)
    }
    .font(.headline).controlSize(.large).musicGlassButton(prominent: true)
    .buttonBorderShape(.capsule).disabled(tracks.isEmpty)
    .accessibilityIdentifier("playAll")
  }
}

private struct AlbumView: View {
  @Environment(\.dismiss) private var dismiss
  let library: MusicLibrary
  let player: MusicPlayer
  let id: String
  let open: (LibraryRoute) -> Void
  @State private var tint: CoverTint?
  @State private var showsTitle = false

  var body: some View {
    let album = library.catalog.album(id)
    List {
      if let album {
        header(album).libraryRow().padding(.top, 8).padding(.bottom, 12)
          .onAppear { showsTitle = false }.onDisappear { showsTitle = true }
        let discs = Dictionary(grouping: album.tracks) { $0.discNumber ?? 1 }
        ForEach(discs.keys.sorted(), id: \.self) { disc in
          if discs.count > 1 {
            Text("Disc \(disc)").font(.headline).accessibilityAddTraits(.isHeader)
              .libraryRow().padding(.top, 16).padding(.bottom, 4)
          }
          ForEach(discs[disc]!) { track in
            SongButton(
              library: library, player: player, track: track, tracks: album.tracks, album: album,
              open: open
            )
            .libraryRow()
          }
        }
      }
    }
    .listStyle(.plain).scrollContentBackground(.hidden)
    .contentMargins(.bottom, 28, for: .scrollContent)
    .coverBackdrop(tint)
    .readsCoverTint(of: album?.cover, into: $tint)
    .navigationTitle(album?.title ?? "").navigationBarTitleDisplayMode(.inline)
    .toolbar {
      // The header already says the name; the bar takes over once the header scrolls away.
      ToolbarItem(placement: .principal) {
        Text(album?.title ?? "").font(.headline).lineLimit(1)
          .opacity(showsTitle ? 1 : 0).accessibilityHidden(!showsTitle)
          .animation(.easeInOut(duration: 0.2), value: showsTitle)
      }
    }
    // The last song can be removed, or the folder disconnected, while the album is open.
    .onChange(of: album == nil) { if album == nil { dismiss() } }
  }

  private func header(_ album: Album) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .center, spacing: 24) {
        TrackArtwork(track: album.cover, size: .full).frame(width: 200, height: 200)
        details(album, alignment: .leading).frame(minWidth: 300, maxWidth: .infinity)
      }
      VStack(spacing: 18) {
        TrackArtwork(track: album.cover, size: .full).frame(width: 248, height: 248)
          .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        details(album, alignment: .center)
      }
      .frame(maxWidth: .infinity)
    }
  }

  private func details(_ album: Album, alignment: HorizontalAlignment) -> some View {
    VStack(alignment: alignment, spacing: 4) {
      Text(album.title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
      if let artist = library.catalog.artist(of: album) {
        Button {
          open(.artist(artist.id))
        } label: {
          LinkLabel(text: artist.name).font(.body)
        }
        .buttonStyle(.plain).accessibilityIdentifier("albumArtist")
      } else {
        Text(album.displayArtist).foregroundStyle(Palette.secondaryText)
      }
      Text(summary(album)).font(.subheadline).foregroundStyle(Palette.secondaryText)
        .padding(.bottom, 14)
      PlayAllButton(player: player, tracks: album.tracks)
    }
    .multilineTextAlignment(alignment == .center ? .center : .leading)
    // Without this the row cuts a long title to one line at large text sizes.
    .fixedSize(horizontal: false, vertical: true)
  }

  private func summary(_ album: Album) -> String {
    [
      album.year.map { String($0) }, String(localized: "\(album.tracks.count) songs"),
      album.duration.lengthText,
    ]
    .compactMap { $0 }.joined(separator: " · ")
  }
}

private struct ArtistView: View {
  @Environment(\.dismiss) private var dismiss
  let library: MusicLibrary
  let player: MusicPlayer
  let id: String
  let open: (LibraryRoute) -> Void

  var body: some View {
    let artist = library.catalog.artist(id)
    List {
      if let artist {
        PlayAllButton(player: player, tracks: artist.tracks)
          .libraryRow().padding(.top, 8).padding(.bottom, 20)
        if !artist.albums.isEmpty {
          ListHeading(text: "Albums")
          AlbumGrid(albums: artist.albums, showsYears: true, open: open)
            .libraryRow().padding(.top, 8).padding(.bottom, 24)
        }
        let songs = artist.songsWithoutAlbum
        if !songs.isEmpty {
          if !artist.albums.isEmpty { ListHeading(text: "Songs") }
          ForEach(songs) { track in
            SongButton(
              library: library, player: player, track: track, tracks: songs, open: open
            )
            .libraryRow()
          }
        }
      }
    }
    .listStyle(.plain).scrollContentBackground(.hidden)
    .contentMargins(.bottom, 28, for: .scrollContent)
    .background(Palette.background)
    .navigationTitle(artist?.name ?? "").navigationBarTitleDisplayMode(.large)
    .onChange(of: artist == nil) { if artist == nil { dismiss() } }
  }
}

struct ListHeading: View {
  let text: LocalizedStringKey

  var body: some View {
    Text(text).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader).libraryRow()
  }
}

/// A name that opens a page, with a full touch target.
struct LinkLabel: View {
  let text: String

  var body: some View {
    HStack(spacing: 5) {
      Text(text).multilineTextAlignment(.center)
      Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
        .accessibilityHidden(true)
    }
    .foregroundStyle(Palette.secondaryText)
    .frame(minHeight: 44).contentShape(.rect)
  }
}

extension Double {
  /// "47 min" or "1 hr, 12 min", in the person's language.
  fileprivate var lengthText: String {
    let units: Set<Duration.UnitsFormatStyle.Unit> = self < 60 ? [.seconds] : [.hours, .minutes]
    return Duration.seconds(self).formatted(
      .units(allowed: units, width: .abbreviated, fractionalPart: .hide))
  }
}
