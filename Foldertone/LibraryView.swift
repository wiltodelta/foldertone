import SwiftUI
import UniformTypeIdentifiers

enum Palette {
  static let accent = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.72, green: 0.64, blue: 1, alpha: 1)
        : UIColor(red: 0.39, green: 0.27, blue: 0.82, alpha: 1)
    })
  static let button = Color(red: 0.39, green: 0.27, blue: 0.82)
  static let background = Color(uiColor: .systemGroupedBackground)
  /// The system secondary color measures 3.3:1 on the light grouped background.
  static let secondaryText = Color(uiColor: .label).opacity(0.72)
}

/// The widest that rows and the mini-player grow.
let pageWidth: CGFloat = 680

extension EnvironmentValues {
  /// The side margin of system titles: 16 points, or 20 on phones at least 414 points wide.
  /// `scenePadding` stays at 16 inside a List.
  @Entry var pageMargin: CGFloat = 16
}

private struct PageMargins: ViewModifier {
  @Environment(\.pageMargin) private var margin

  func body(content: Content) -> some View { content.padding(.horizontal, margin) }
}

private struct PageMarginReader: ViewModifier {
  @State private var margin: CGFloat = 16

  func body(content: Content) -> some View {
    content.environment(\.pageMargin, margin)
      .onGeometryChange(for: CGFloat.self) {
        let width = $0.size.width + $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing
        return width >= 414 ? 20 : 16
      } action: {
        margin = $0
      }
  }
}

extension View {
  func pageMargins() -> some View { modifier(PageMargins()) }

  /// A borderless, transparent library List row with a width cap, in line with the page's title.
  func libraryRow() -> some View {
    frame(maxWidth: pageWidth, alignment: .leading).frame(maxWidth: .infinity)
      .pageMargins().listRowInsets(EdgeInsets())
      .listRowBackground(Color.clear).listRowSeparator(.hidden)
  }

  /// Gives the player's secondary buttons one size and marks an active mode.
  fileprivate func modeIndicator(_ active: Bool = false) -> some View {
    frame(width: 20, height: 20).overlay(alignment: .bottom) {
      if active {
        Circle().fill(Color(uiColor: .label)).frame(width: 6, height: 6).offset(y: 8)
          .accessibilityHidden(true)
      }
    }
  }

  @ViewBuilder
  func musicGlassButton(prominent: Bool = false) -> some View {
    if #available(iOS 26, *) {
      if prominent {
        buttonStyle(.glassProminent).tint(Palette.button)
      } else {
        buttonStyle(.glass)
      }
    } else if prominent {
      buttonStyle(.borderedProminent).tint(Palette.button)
    } else {
      buttonStyle(.bordered)
    }
  }

  @ViewBuilder
  fileprivate func musicGlassSurface(cornerRadius: CGFloat) -> some View {
    if #available(iOS 26, *) {
      glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
    } else {
      background(.regularMaterial, in: .rect(cornerRadius: cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(.primary.opacity(0.05)))
    }
  }

  @ViewBuilder
  fileprivate func musicGlassGroup(spacing: CGFloat) -> some View {
    if #available(iOS 26, *) {
      GlassEffectContainer(spacing: spacing) { self }
    } else {
      self
    }
  }
}

/// The leading control that closes a single-view sheet; iOS 26 draws its own close button.
/// The identifier finds it on iPhone Duo too, which moves bar items out of the navigation bar.
private struct SheetCloseButton: View {
  let id: String
  let action: () -> Void

  var body: some View {
    Group {
      if #available(iOS 26, *) {
        Button(role: .close, action: action)
      } else {
        Button("Close", systemImage: "xmark", action: action).labelStyle(.iconOnly)
      }
    }
    .accessibilityIdentifier(id)
  }
}

extension View {
  /// The compact player at the bottom of the library and every page below it.
  func miniPlayer(_ player: MusicPlayer, show: @escaping () -> Void) -> some View {
    safeAreaInset(edge: .bottom) {
      if let track = player.current {
        SearchAwareInset {
          MiniPlayer(player: player, track: track, open: show)
            .frame(maxWidth: pageWidth).pageMargins().padding(.bottom, 8)
        }
      }
    }
  }

  /// Tells why a track did not play. An alert from a covered screen closes the sheet above it,
  /// so the screen on top asks for it.
  fileprivate func playbackAlert(_ player: MusicPlayer, isOnTop: Bool) -> some View {
    alert(
      "Could not play track",
      isPresented: Binding(
        get: { isOnTop && player.errorMessage != nil },
        set: { if !$0 && isOnTop { player.errorMessage = nil } }
      )
    ) {
      Button("OK") { player.errorMessage = nil }
    } message: {
      Text(player.errorMessage ?? "")
    }
  }

  /// An empty grouped List turns white, so a page would flash as its last row goes.
  fileprivate func keepsGroupedBackground() -> some View {
    scrollContentBackground(.hidden).background(Palette.background)
  }

  /// Playback controls keep their order in right-to-left languages, as their glyphs do.
  fileprivate func mediaDirection() -> some View { environment(\.layoutDirection, .leftToRight) }
}

private enum AppLinks {
  static let privacy = URL(string: "https://wiltodelta.com/projects/foldertone/privacy/")!
  static let support = URL(string: "https://wiltodelta.com/projects/foldertone/support/")!
}

struct LibraryView: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Bindable var library: MusicLibrary
  let player: MusicPlayer
  @State private var choosingMusic = false
  @State private var showingPlayer = false
  @State private var query = ""
  @AppStorage("selectedPlaylistID") private var selectedPlaylistID = ""
  @State private var managingSources = false
  @State private var pendingPlaybackPath: String?
  @State private var path: [LibraryRoute] = []

  private var selectedPlaylist: Playlist? {
    library.playlists.first { $0.id == selectedPlaylistID }
  }

  private var playbackContext: PlaybackContext {
    guard query.isEmpty else { return .selection }
    if let playlist = selectedPlaylist { return .playlist(playlist.id) }
    return .library
  }

  private var playlistTitle: String { selectedPlaylist?.name ?? String(localized: "All Music") }

  private var playlistTracks: [Track] {
    guard let playlist = selectedPlaylist else { return library.tracks }
    return library.tracks(in: playlist)
  }

  private func matches(_ text: String) -> Bool { text.localizedCaseInsensitiveContains(query) }

  private func filtered(_ tracks: [Track]) -> [Track] {
    guard !query.isEmpty else { return tracks }
    return tracks.filter {
      matches($0.title) || matches($0.displayArtist) || $0.album.map(matches) == true
    }
  }

  /// The albums of the selected playlist, or those a search finds in it.
  private func albums(in tracks: [Track]) -> [Album] {
    let albums: [Album]
    if selectedPlaylist == nil {
      albums = library.catalog.albums
    } else {
      let ids = Set(tracks.map(\.id))
      albums = library.catalog.albums.filter { $0.tracks.contains { ids.contains($0.id) } }
    }
    guard !query.isEmpty else { return albums }
    return albums.filter { matches($0.title) || matches($0.displayArtist) }
  }

  private func artists(in tracks: [Track]) -> [Artist] {
    guard !query.isEmpty else { return [] }
    let ids = Set(tracks.map(\.id))
    return library.catalog.artists.filter { artist in
      matches(artist.name) && artist.tracks.contains { ids.contains($0.id) }
    }
  }

  var body: some View {
    let tracks = playlistTracks
    let filtered = filtered(tracks)
    NavigationStack(path: $path) {
      // A plain List keeps the earlier scroll layout and adds native swipe actions on songs.
      List {
        if library.tracks.isEmpty && library.playlists.isEmpty {
          emptyLibrary.libraryRow().padding(.top, 16)
        } else {
          libraryHeader(count: tracks.count, filtered: filtered)
            .libraryRow().padding(.top, 16).padding(.bottom, 20)
          let artists = artists(in: tracks)
          let albums = albums(in: tracks)
          if !artists.isEmpty { artistRows(artists) }
          if albums.count > 1 || (!query.isEmpty && !albums.isEmpty) { albumShelf(albums) }
          // While searching, what was found comes first and Play All stands by the songs it plays.
          if !query.isEmpty && !filtered.isEmpty {
            ListHeading(text: "Songs").padding(.vertical, 6)
            playAllButton(filtered).libraryRow().padding(.vertical, 6)
          }
          ForEach(filtered) { track in
            SongButton(
              library: library, player: player, track: track, tracks: filtered,
              context: playbackContext, playlistID: selectedPlaylist?.id, open: open
            )
            .libraryRow()
          }
          if filtered.isEmpty && artists.isEmpty && albums.isEmpty {
            Group {
              if !query.isEmpty {
                ContentUnavailableView.search(text: query)
              } else {
                emptyPlaylist
              }
            }
            .libraryRow()
          }
        }
      }
      .listStyle(.plain)
      // Inside the searchable content, so the inset can see whether search is active.
      .miniPlayer(player) { showingPlayer = true }
      .modifier(
        LibraryLinks(
          library: library, player: player, showPlayer: { showingPlayer = true }, open: open)
      )
      .scrollContentBackground(.hidden)
      .contentMargins(.bottom, 28, for: .scrollContent)
      .background(Palette.background)
      .navigationTitle("Foldertone")
      .navigationBarTitleDisplayMode(.large)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          if !library.connections.isEmpty {
            Button("Folders", systemImage: "folder") { managingSources = true }
              .accessibilityIdentifier("sourceSettings")
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Add from Files", systemImage: "plus") { choosingMusic = true }
            .accessibilityHint("Choose audio files or folders from Files")
            .accessibilityIdentifier("addMusic")
        }
      }
      .modifier(LibrarySearch(query: $query, isEnabled: !library.tracks.isEmpty))
      .scrollDismissesKeyboard(.interactively)
      .refreshable { await library.refresh() }
      .fileImporter(
        isPresented: $choosingMusic, allowedContentTypes: [.folder, .audio],
        allowsMultipleSelection: true
      ) { result in
        do { openSelection(try result.get()) } catch {
          library.errorMessage = error.localizedDescription
        }
      }
      .onOpenURL { url in
        if url.isFileURL { openSelection([url]) }
      }
      .task {
        #if DEBUG
          if ProcessInfo.processInfo.arguments.contains("--sample-file") {
            do {
              let folder = try SampleLibrary.create()
              openSelection([folder.appendingPathComponent("01 - Slow morning.wav")])
            } catch { library.errorMessage = error.localizedDescription }
          }
        #endif
      }
      .sheet(isPresented: $showingPlayer) {
        PlayerView(player: player, catalog: library.catalog) { route in
          showingPlayer = false
          open(route)
        }
      }
      .sheet(isPresented: $managingSources) { SourceManagerView(library: library) }
      .onChange(of: library.playlists.map(\.id), initial: true) {
        if !selectedPlaylistID.isEmpty && selectedPlaylist == nil { selectedPlaylistID = "" }
      }
      .onChange(of: library.tracks) { playPendingSelection() }
      .onChange(of: player.current?.id) {
        if player.current == nil { showingPlayer = false }
      }
      .alert(
        "Could not update library",
        isPresented: Binding(
          get: { library.errorMessage != nil }, set: { if !$0 { library.errorMessage = nil } }
        )
      ) {
        Button("OK") { library.errorMessage = nil }
      } message: {
        Text(library.errorMessage ?? "")
      }
      .playbackAlert(player, isOnTop: !showingPlayer && !managingSources)
    }
    .modifier(PageMarginReader())
    .tint(Palette.accent)
  }

  /// Why there are no songs: they are on their way, out of reach, removed, or not there.
  @ViewBuilder
  private var emptyPlaylist: some View {
    if library.isRefreshing || library.outcome == .downloading {
      ProgressView(library.status).controlSize(.large)
        .frame(maxWidth: .infinity).padding(.top, 60)
    } else if library.outcome == .failed {
      ContentUnavailableView(library.status, systemImage: "exclamationmark.triangle")
    } else {
      let hasRemoved = library.connections.contains {
        $0.removedCount > 0 && (selectedPlaylist == nil || $0.id == selectedPlaylistID)
      }
      ContentUnavailableView(
        "This playlist is empty", systemImage: "music.note.list",
        description: (hasRemoved
          ? Text(
            "Restore a song to bring it back to the playlist and All Music. Its file stays in Files."
          )
          : Text("Add audio files anywhere in its folder."))
          .foregroundStyle(Palette.secondaryText))
    }
  }

  private var emptyLibrary: some View {
    // A song the user removed is not waited for, so the library offers a fresh start.
    let summary =
      library.connections.contains { $0.removedCount == 0 } ? library.sourceSummary : nil
    return VStack(spacing: 22) {
      RecordArtwork().frame(width: 168, height: 168).padding(.top, 30)
      VStack(spacing: 10) {
        Text(summary ?? String(localized: "A home for your music."))
          .font(.title2.weight(.semibold)).multilineTextAlignment(.center)
        Text(
          summary == nil
            ? String(
              localized: "Choose a folder to make a playlist,\nor open a song to start listening.")
            : library.status
        )
        .font(.body).foregroundStyle(Palette.secondaryText).multilineTextAlignment(.center)
      }
      Button(
        summary == nil ? "Choose Files or Folders" : "Retry",
        systemImage: summary == nil ? "folder" : "arrow.clockwise"
      ) {
        if summary == nil {
          choosingMusic = true
        } else {
          Task { await library.refresh() }
        }
      }
      // A List row restyles a bare label; keep the glyph beside the title.
      .labelStyle(.titleAndIcon)
      .font(.headline).musicGlassButton(prominent: true)
      // The title wraps at the largest text sizes, where a capsule would cut into its glyph.
      .buttonBorderShape(
        dynamicTypeSize.isAccessibilitySize ? .roundedRectangle(radius: 28) : .capsule
      )
      .controlSize(.large).disabled(library.isRefreshing)
      Link(destination: AppLinks.privacy) {
        // A List row would draw the link as plain text.
        Text("Privacy Policy").font(.footnote).foregroundStyle(Palette.accent)
          .frame(minHeight: 44).contentShape(.rect)
      }
      .accessibilityIdentifier("privacyPolicy")
    }
    .frame(maxWidth: .infinity).padding(.bottom, 24)
  }

  private func libraryHeader(count: Int, filtered: [Track]) -> some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack {
        Menu {
          Picker("Playlist", selection: $selectedPlaylistID) {
            Text("All Music").tag("")
            ForEach(library.playlists) { playlist in
              Text(playlist.name).tag(playlist.id)
            }
          }.pickerStyle(.inline)
          Divider()
          Button("Folders", systemImage: "folder") {
            managingSources = true
          }
          .accessibilityIdentifier("manageSources")
        } label: {
          HStack(spacing: 6) {
            Text(playlistTitle).font(.headline).lineLimit(
              dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
          }.padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 44)
        }
        .buttonStyle(.plain).musicGlassSurface(cornerRadius: 24)
        .foregroundStyle(.primary)
        .accessibilityLabel("Playlist")
        .accessibilityValue(playlistTitle)
        .accessibilityIdentifier("playlistPicker")
        Text(count, format: .number).font(.subheadline.monospacedDigit())
          .foregroundStyle(
            Palette.secondaryText
          )
          .accessibilityLabel(Text("\(count) songs"))
        Spacer()
      }
      if query.isEmpty {
        // Without songs the empty list itself says what is going on.
        if count > 0 || (!library.isRefreshing && library.outcome == .complete) {
          HStack(spacing: 8) {
            if library.isRefreshing {
              ProgressView().controlSize(.mini)
            } else if library.outcome == .failed {
              Image(systemName: "exclamationmark.triangle.fill").font(.caption)
                .foregroundStyle(.orange).accessibilityHidden(true)
            }
            Text(library.status).font(.caption).foregroundStyle(Palette.secondaryText)
          }
        }
        playAllButton(filtered)
      }
    }
  }

  private func playAllButton(_ tracks: [Track]) -> some View {
    PlayAllButton(player: player, tracks: tracks, context: playbackContext)
  }

  @ViewBuilder
  private func albumShelf(_ albums: [Album]) -> some View {
    Group {
      if query.isEmpty && selectedPlaylist == nil {
        Button {
          open(.albums)
        } label: {
          HStack(spacing: 6) {
            Text("Albums").font(.title3.weight(.semibold))
            Image(systemName: "chevron.forward").font(.subheadline.weight(.semibold))
              .foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
          }
          .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityIdentifier("allAlbums").libraryRow()
      } else {
        ListHeading(text: "Albums").padding(.vertical, 10)
      }
    }
    AlbumShelf(albums: albums, open: open)
      .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
      .padding(.bottom, 20)
    if query.isEmpty { ListHeading(text: "Songs").padding(.vertical, 6) }
  }

  @ViewBuilder
  private func artistRows(_ artists: [Artist]) -> some View {
    ListHeading(text: "Artists").padding(.bottom, 4)
    ForEach(artists) { artist in
      Button {
        open(.artist(artist.id))
      } label: {
        HStack(spacing: 14) {
          if !dynamicTypeSize.isAccessibilitySize {
            TrackArtwork(track: artist.albums.first?.cover ?? artist.tracks.first)
              .frame(width: 44, height: 44).clipShape(.circle)
          }
          Text(artist.name).font(.body.weight(.medium))
          Spacer(minLength: 0)
          Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
        }
        .padding(.vertical, 8).contentShape(.rect)
      }
      .buttonStyle(.plain).accessibilityIdentifier("artist-\(artist.name)").libraryRow()
    }
  }

  private func open(_ route: LibraryRoute) {
    if path.last != route { path.append(route) }
  }

  private func openSelection(_ urls: [URL]) {
    do {
      let previous = Set(library.playlists.map(\.id))
      let singleFile = try library.addSources(urls)
      pendingPlaybackPath = singleFile.map { LibraryStorage.path($0) }
      selectedPlaylistID = library.playlists.last { !previous.contains($0.id) }?.id ?? ""
      Task {
        await library.refresh()
        playPendingSelection()
      }
    } catch { library.errorMessage = error.localizedDescription }
  }

  private func playPendingSelection() {
    guard let path = pendingPlaybackPath,
      let track = library.tracks.first(where: { $0.sourcePath == path })
    else { return }
    pendingPlaybackPath = nil
    player.play(track, in: [track])
  }
}

struct RecordArtwork: View {
  var body: some View {
    GeometryReader { geometry in
      let scale = geometry.size.width / 168
      ZStack {
        RoundedRectangle(cornerRadius: 36 * scale).fill(
          LinearGradient(
            colors: [
              Color(red: 0.79, green: 0.75, blue: 0.95), Color(red: 0.60, green: 0.55, blue: 0.82),
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing))
        Circle().fill(Color(white: 0.13)).padding(22 * scale)
        ForEach(0..<5) { index in
          Circle().stroke(.white.opacity(0.10), lineWidth: 1).padding(
            CGFloat(28 + index * 7) * scale)
        }
        Circle().fill(Color(red: 0.81, green: 0.91, blue: 0.63)).padding(62 * scale)
        Circle().fill(Color(white: 0.13)).padding(79 * scale)
      }
    }
    .accessibilityHidden(true)
  }
}

enum RowPlayback {
  case playing, paused
}

struct TrackRow: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let track: Track
  var playback: RowPlayback? = nil
  /// On its album's page a song shows its number, and its artist only when it differs.
  var album: Album? = nil

  var body: some View {
    HStack(spacing: 14) {
      if album != nil {
        Text(track.trackNumber.map { String($0) } ?? "")
          .font(.body.monospacedDigit()).foregroundStyle(Palette.secondaryText)
          .frame(minWidth: 26, alignment: .leading).accessibilityHidden(true)
      } else if !dynamicTypeSize.isAccessibilitySize {
        TrackArtwork(track: track).frame(width: 52, height: 52)
      }
      VStack(alignment: .leading, spacing: 5) {
        Text(track.title).font(.body.weight(.medium)).foregroundStyle(.primary)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        if album?.artist != track.displayArtist {
          Text(track.displayArtist).font(.subheadline).foregroundStyle(Palette.secondaryText)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        }
        if dynamicTypeSize.isAccessibilitySize {
          Text(track.duration.clockText).font(.caption.monospacedDigit()).foregroundStyle(
            Palette.secondaryText)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if let playback {
        // The waveform pulses while the song plays and holds still when paused or with Reduce Motion.
        Image(systemName: playback == .playing ? "waveform" : "pause.fill")
          .symbolEffect(
            .variableColor.iterative.dimInactiveLayers.nonReversing, options: .repeating,
            isActive: playback == .playing && !reduceMotion
          )
          .foregroundStyle(Palette.accent)
          .accessibilityLabel(playback == .playing ? "Now Playing" : "Paused")
      } else if !dynamicTypeSize.isAccessibilitySize {
        Text(track.duration.clockText).font(.caption.monospacedDigit()).foregroundStyle(
          Palette.secondaryText)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

/// Hides the mini-player while search is active: search then sits at the bottom, above the
/// keyboard, where the mini-player would cover it.
private struct SearchAwareInset<Content: View>: View {
  @ViewBuilder let content: Content
  @Environment(\.isSearching) private var isSearching

  var body: some View {
    if !isSearching { content }
  }
}

/// Search appears once there is something to find.
private struct LibrarySearch: ViewModifier {
  @Binding var query: String
  let isEnabled: Bool

  func body(content: Content) -> some View {
    if isEnabled || !query.isEmpty {
      content.searchable(text: $query, prompt: "Find a song, artist or album")
    } else {
      content
    }
  }
}

struct MiniPlayer: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let player: MusicPlayer
  let track: Track
  let open: () -> Void

  var body: some View {
    HStack(spacing: 8) {
      Button(action: open) {
        HStack(spacing: 12) {
          if !dynamicTypeSize.isAccessibilitySize {
            TrackArtwork(track: track).frame(width: 44, height: 44)
          }
          VStack(alignment: .leading, spacing: 3) {
            Text(track.title).font(.subheadline.weight(.semibold))
              .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            Text(player.isLoading ? String(localized: "Loading…") : track.displayArtist).font(
              .caption
            ).foregroundStyle(
              Palette.secondaryText
            ).lineLimit(1)
          }
          Spacer(minLength: 0)
        }.contentShape(.rect)
      }
      // The bar stays over the list, so the largest sizes would leave little of it.
      .dynamicTypeSize(...DynamicTypeSize.accessibility2)
      .buttonStyle(.plain).accessibilityIdentifier("openPlayer")
      .accessibilityHint("Now Playing")
      // The 44-point frame sits inside the label so the whole target takes the tap;
      // outside it, only the glyph is hittable.
      // Icon controls keep their size, as the player's transport does; labels stay available.
      HStack(spacing: 8) {
        Button {
          player.toggle()
        } label: {
          Label(
            player.isPlaying ? "Pause" : "Play",
            systemImage: player.isPlaying ? "pause.fill" : "play.fill"
          )
          .labelStyle(.iconOnly).font(.title3).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityIdentifier("miniPlayPause")
        Button {
          player.next()
        } label: {
          Label("Next Track", systemImage: "forward.end.fill")
            .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(.rect)
        }
      }
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge).mediaDirection()
    }
    .padding(12).musicGlassSurface(cornerRadius: 28)
    // The whole bar takes touches, so a near miss never reaches the track row behind it.
    .contentShape(.rect(cornerRadius: 28))
  }
}

struct PlayerView: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  let player: MusicPlayer
  let catalog: MusicCatalog
  /// Closes the player and opens an album or an artist in the library.
  let open: (LibraryRoute) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var tint: CoverTint?
  @State private var scrubPosition = 0.0
  @State private var isScrubbing = false
  @State private var showingQueue = false

  private func transportControls(compact: Bool = false) -> some View {
    let layout =
      compact ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 16))
    return layout {
      HStack(spacing: compact ? 16 : 36) {
        Button {
          player.previous()
        } label: {
          Label("Previous Track", systemImage: "backward.end.fill")
            .font(.title2).frame(width: 32, height: 32)
        }
        .musicGlassButton().buttonBorderShape(.circle)
        Button {
          player.toggle()
        } label: {
          Label(
            player.isPlaying ? "Pause" : "Play",
            systemImage: player.isPlaying ? "pause.fill" : "play.fill"
          ).font(.title).frame(width: compact ? 40 : 64, height: compact ? 40 : 64)
        }
        .musicGlassButton(prominent: true)
        .buttonBorderShape(.circle)
        .accessibilityIdentifier("playerPlayPause")
        Button {
          player.next()
        } label: {
          Label("Next Track", systemImage: "forward.end.fill")
            .font(.title2).frame(width: 32, height: 32)
        }
        .musicGlassButton().buttonBorderShape(.circle)
        .accessibilityIdentifier("playerNext")
      }.labelStyle(.iconOnly)
      HStack {
        Button {
          player.toggleShuffle()
        } label: {
          Label("Shuffle", systemImage: "shuffle").modeIndicator(player.isShuffled)
        }
        .foregroundStyle(player.isShuffled ? Palette.accent : Palette.secondaryText)
        .accessibilityValue(player.isShuffled ? "On" : "Off")
        .accessibilityIdentifier("toggleShuffle")
        Spacer()
        Button {
          showingQueue = true
        } label: {
          Label("Up Next", systemImage: "list.bullet").modeIndicator()
        }
        Spacer()
        Button {
          player.cycleRepeat()
        } label: {
          Label("Repeat", systemImage: player.repeatMode == .track ? "repeat.1" : "repeat")
            .modeIndicator(player.repeatMode != .off)
        }
        .foregroundStyle(player.repeatMode == .off ? Palette.secondaryText : Palette.accent)
        .accessibilityValue(Text(player.repeatMode.title))
        .accessibilityIdentifier("cycleRepeat")
      }
      .labelStyle(.iconOnly).font(.title3)
      .musicGlassButton().buttonBorderShape(.circle).controlSize(.large)
      .frame(maxWidth: compact ? 180 : .infinity)
    }
    // Closer than the rows are apart, or the glass of Play and Up Next runs together.
    .musicGlassGroup(spacing: 4)
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge).mediaDirection()
    .frame(maxWidth: 520).frame(maxWidth: .infinity)
    .padding(.horizontal, compact ? 0 : 32).padding(.top, 12).padding(.bottom, 16)
    .background(Palette.background)
  }

  private var trackMetadata: some View {
    VStack(spacing: 0) {
      Text(player.current?.title ?? "").font(.title.weight(.bold)).multilineTextAlignment(
        .center)
      if let track = player.current {
        if let artist = catalog.artist(of: track) {
          Button {
            open(.artist(artist.id))
          } label: {
            LinkLabel(text: track.displayArtist).font(.body)
          }
          .accessibilityHint("Go to Artist").accessibilityIdentifier("openArtist")
        } else {
          Text(track.displayArtist).font(.body).foregroundStyle(Palette.secondaryText)
            .multilineTextAlignment(.center).padding(.top, 8)
        }
        if let album = catalog.album(of: track) {
          Button {
            open(.album(album.id))
          } label: {
            LinkLabel(
              text: [album.title, track.year.map { String($0) }].compactMap { $0 }
                .joined(separator: " · ")
            ).font(.subheadline)
          }
          .accessibilityHint("Go to Album").accessibilityIdentifier("openAlbum")
        }
      }
    }
    .buttonStyle(.plain)
  }

  private var timeline: some View {
    VStack(spacing: 4) {
      Slider(
        value: Binding(
          get: { isScrubbing ? scrubPosition : player.elapsed }, set: { scrubPosition = $0 }
        ),
        in: 0...max(player.current?.duration ?? 0, 1),
        onEditingChanged: { editing in
          if editing {
            scrubPosition = player.elapsed
          } else {
            player.seek(to: scrubPosition)
          }
          isScrubbing = editing
        }
      )
      .accessibilityLabel("Playback position")
      .accessibilityValue(
        Text(
          verbatim: Duration.seconds((isScrubbing ? scrubPosition : player.elapsed).rounded(.down))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        )
      )
      HStack {
        Text((isScrubbing ? scrubPosition : player.elapsed).clockText)
        Spacer()
        Text((player.current?.duration ?? 0).clockText)
      }.font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryText)
    }
    .mediaDirection()
  }

  var body: some View {
    NavigationStack {
      GeometryReader { geometry in
        let coverSize =
          dynamicTypeSize.isAccessibilitySize
          ? 120
          // What the title, the timeline and the controls leave, so a short screen shows them all.
          : min(400, max(120, min(geometry.size.width - 64, geometry.size.height - 410)))
        if geometry.size.width > geometry.size.height {
          HStack(spacing: 24) {
            if !dynamicTypeSize.isAccessibilitySize && geometry.size.width >= 700 {
              TrackArtwork(track: player.current, size: .full)
                .frame(
                  width: min(180, geometry.size.height * 0.65),
                  height: min(180, geometry.size.height * 0.65)
                )
            }
            VStack(spacing: 0) {
              ScrollView {
                VStack(spacing: 16) {
                  trackMetadata
                  timeline
                }
                .frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 16)
              }
              transportControls(compact: true)
            }
          }.padding(.horizontal, 24)
        } else {
          ScrollView {
            VStack(spacing: 24) {
              TrackArtwork(track: player.current, size: .full)
                .frame(width: coverSize, height: coverSize)
                .shadow(color: .black.opacity(0.18), radius: 20, y: 10).padding(.top, 8)
              trackMetadata
              timeline
            }
            .padding(.horizontal, 32).padding(.bottom, 24)
            .frame(maxWidth: 520).frame(maxWidth: .infinity)
          }
          .safeAreaInset(edge: .bottom, spacing: 0) { transportControls() }
        }
      }
      .coverBackdrop(tint)
      .readsCoverTint(of: player.current, into: $tint)
      .navigationTitle("Now Playing").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          SheetCloseButton(id: "closePlayer") { dismiss() }
        }
      }
    }
    .playbackAlert(player, isOnTop: !showingQueue)
    .sheet(isPresented: $showingQueue) {
      let upNext = player.upNext
      NavigationStack {
        List(upNext) { track in
          Button {
            player.playQueued(track)
            showingQueue = false
          } label: {
            TrackRow(track: track).padding(.vertical, 4)
          }
          .buttonStyle(.plain)
        }
        .overlay {
          if upNext.isEmpty {
            ContentUnavailableView("You’re all caught up", systemImage: "music.note.list")
          }
        }
        .keepsGroupedBackground()
        .navigationTitle("Up Next").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            SheetCloseButton(id: "closeUpNext") { showingQueue = false }
          }
        }
      }
    }
    .tint(Palette.accent)
  }
}

extension Double {
  var clockText: String {
    let seconds = isFinite ? max(0, Int(self)) : 0
    return Duration.seconds(seconds).formatted(
      .time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
  }
}

struct SourceManagerView: View {
  let library: MusicLibrary
  @Environment(\.dismiss) private var dismiss
  @State private var editing: MusicSource?
  @State private var reconnecting: MusicSource?
  @State private var choosingReplacement = false
  @State private var disconnecting: MusicSource?
  @State private var errorMessage: String?
  /// The opened source's ID; emptied when that source is disconnected from its own screen.
  @State private var path: [String] = []

  var body: some View {
    let sources = library.connections
    NavigationStack(path: $path) {
      List {
        Section {
          ForEach(sources) { source in
            NavigationLink(value: source.id) {
              Label(source.name, systemImage: source.isFolder ? "folder" : "music.note")
            }
            .accessibilityIdentifier("source-\(source.name)")
            .swipeActions {
              // As for songs, the accent tint would otherwise recolor destructive actions.
              Button("Disconnect", role: .destructive) { disconnecting = source }.tint(.red)
            }
            .contextMenu {
              Button("Rename", systemImage: "pencil") { editing = source }
              Button("Disconnect", systemImage: "minus.circle", role: .destructive) {
                disconnecting = source
              }
              .tint(.red)
            }
          }
          .disabled(library.isRefreshing)
        } header: {
          SyncNote(library: library)
        } footer: {
          Text(
            "Folders become playlists. Disconnecting a source leaves its original files in Files."
          )
          .foregroundStyle(Palette.secondaryText)
        }
        Section {
          Toggle(
            "Find Missing Covers",
            isOn: Binding(get: { library.findsCovers }, set: { library.setFindsCovers($0) })
          )
          // The accent is too pale in the dark for the white knob.
          .tint(Palette.button).accessibilityIdentifier("findCovers")
        } footer: {
          Text(
            "Sends the artist and album, or the song title, to MusicBrainz and downloads covers from the Cover Art Archive. Turning this off removes the covers it found."
          )
          .foregroundStyle(Palette.secondaryText)
        }
        Section {
          Link("Privacy Policy", destination: AppLinks.privacy)
          Link("Support", destination: AppLinks.support)
        }
      }
      .navigationDestination(for: String.self) { id in
        if let source = sources.first(where: { $0.id == id }) { sourceDetail(source) }
      }
      .navigationTitle("Folders")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          SheetCloseButton(id: "closeSources") { dismiss() }
        }
      }
    }
    .sheet(item: $editing) { source in RenameSourceView(library: library, source: source) }
    .fileImporter(
      isPresented: $choosingReplacement,
      allowedContentTypes: reconnecting?.isFolder == true ? [.folder] : [.audio]
    ) { result in
      guard let source = reconnecting else { return }
      reconnecting = nil
      switch result {
      case .success(let url):
        Task {
          do { try await library.reconnectSource(id: source.id, to: url) } catch {
            errorMessage = error.localizedDescription
          }
        }
      case .failure(let error):
        if (error as NSError).code != NSUserCancelledError {
          errorMessage = error.localizedDescription
        }
      }
    }
    .confirmationDialog(
      "Disconnect \(disconnecting?.name ?? "")?",
      isPresented: Binding(
        get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }),
      titleVisibility: .visible
    ) {
      Button("Disconnect", role: .destructive) {
        guard let source = disconnecting else { return }
        disconnecting = nil
        path = []
        Task {
          do { try await library.disconnectSource(id: source.id) } catch {
            errorMessage = error.localizedDescription
          }
        }
      }
      Button("Cancel", role: .cancel) { disconnecting = nil }
    } message: {
      Text(
        "This removes the source and its unshared tracks from Foldertone. Original files stay in Files."
      )
    }
    .alert(
      "Could not update source",
      isPresented: Binding(
        get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    ) {
      Button("OK") { errorMessage = nil }
    } message: {
      Text(errorMessage ?? "")
    }
    .tint(Palette.accent)
  }

  /// A source's own actions, one per row as Settings lists them.
  private func sourceDetail(_ source: MusicSource) -> some View {
    List {
      Section {
        Button("Rename") { editing = source }
        Button("Reconnect in Files") {
          reconnecting = source
          choosingReplacement = true
        }
        if source.removedCount > 0 {
          // The count sits before the chevron, as a Settings value does.
          NavigationLink {
            RemovedSongsView(library: library, source: source)
          } label: {
            LabeledContent("Removed Songs", value: source.removedCount, format: .number)
          }
          .accessibilityIdentifier("removedSongs")
        }
      } header: {
        SyncNote(library: library)
      }
      Section {
        Button("Disconnect", role: .destructive) { disconnecting = source }
      }
    }
    .disabled(library.isRefreshing)
    .navigationTitle(source.name)
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// Why the sources cannot be changed for now.
private struct SyncNote: View {
  let library: MusicLibrary

  var body: some View {
    if library.isRefreshing {
      HStack(spacing: 8) {
        ProgressView().controlSize(.mini)
        Text(library.status).font(.subheadline).textCase(nil)
          .foregroundStyle(Palette.secondaryText)
      }
    }
  }
}

/// Songs removed from one source. Restoring one returns it to the playlist and All Music.
struct RemovedSongsView: View {
  let library: MusicLibrary
  let source: MusicSource
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var errorMessage: String?

  var body: some View {
    let tracks = library.removedTracks(in: source.id)
    List {
      Section {
        ForEach(tracks) { track in
          // Beside large text the button would break its title in the middle of the word.
          let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
          layout {
            TrackRow(track: track)
            Button("Restore") {
              do { try library.restore(track, in: source.id) } catch {
                errorMessage = error.localizedDescription
              }
            }
            .buttonStyle(.borderless).frame(minHeight: 44)
            .accessibilityIdentifier("restore-\(track.title)")
          }
        }
      } footer: {
        if !tracks.isEmpty {
          Text(
            "Restore a song to bring it back to the playlist and All Music. Its file stays in Files."
          )
          .foregroundStyle(Palette.secondaryText)
        }
      }
    }
    .overlay {
      if tracks.isEmpty {
        ContentUnavailableView(
          "No Removed Songs", systemImage: "music.note.list",
          description: Text("Songs you remove from \(source.name) appear here.")
            .foregroundStyle(Palette.secondaryText))
      }
    }
    .keepsGroupedBackground()
    .navigationTitle("Removed Songs")
    .alert(
      "Could not restore the song",
      isPresented: Binding(
        get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    ) {
      Button("OK") { errorMessage = nil }
    } message: {
      Text(errorMessage ?? "")
    }
  }
}

struct RenameSourceView: View {
  let library: MusicLibrary
  let source: MusicSource
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @FocusState private var isEditing: Bool
  @State private var errorMessage: String?

  init(library: MusicLibrary, source: MusicSource) {
    self.library = library
    self.source = source
    _name = State(initialValue: source.name)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Name", text: $name).focused($isEditing)
            .submitLabel(.done).onSubmit(save)
        } footer: {
          Text("Only the name in Foldertone changes. The folder or file keeps its name in Files.")
            .foregroundStyle(Palette.secondaryText)
        }
      }
      .navigationTitle("Rename Source")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save", action: save)
            .disabled(
              name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || library.isRefreshing)
        }
      }
      .onAppear { isEditing = true }
      .alert(
        "Could not rename source",
        isPresented: Binding(
          get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
      ) {
        Button("OK") { errorMessage = nil }
      } message: {
        Text(errorMessage ?? "")
      }
    }.tint(Palette.accent)
  }

  private func save() {
    do {
      try library.renameSource(id: source.id, name: name)
      dismiss()
    } catch { errorMessage = error.localizedDescription }
  }
}
