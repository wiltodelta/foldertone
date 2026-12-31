import StoreKit
import SwiftUI

@main
struct FoldertoneApp: App {
  @State private var library = MusicLibrary(
    defaults: LibraryStorage.defaults,
    // UI tests must not depend on the network.
    coverFinder: LibraryStorage.isolated ? nil : CoverFinder())
  @State private var player = MusicPlayer()
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      LibraryView(library: library, player: player)
        .modifier(ReviewPromptTrigger(player: player, scenePhase: scenePhase))
        .defaultAppStorage(LibraryStorage.defaults)
        .task {
          #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            do {
              if arguments.contains("--sample-library") {
                try library.connect(SampleLibrary.create())
              }
              if arguments.contains("--sample-albums") {
                try library.connect(SampleLibrary.createAlbums())
              }
              // scripts/capture-screenshots.sh passes a synthetic folder from the host.
              if let flag = arguments.firstIndex(of: "--library-folder"),
                arguments.indices.contains(flag + 1)
              {
                try library.connect(URL(fileURLWithPath: arguments[flag + 1], isDirectory: true))
              }
            } catch {
              library.errorMessage = error.localizedDescription
            }
          #endif
          await library.activate()
        }
        .onChange(of: scenePhase) {
          if scenePhase == .active {
            Task { await library.activate() }
          } else if scenePhase == .background {
            library.stopObserving()
          }
        }
        .onChange(of: library.tracks, initial: true) {
          player.reconcile(with: library.tracks, playlists: library.playlists)
        }
        // A song another source still holds can leave a playlist without changing the tracks.
        .onChange(of: library.playlists) {
          player.reconcile(with: library.tracks, playlists: library.playlists)
        }
        .onChange(of: library.isRefreshing) {
          guard !library.isRefreshing else { return }
          let protected = Set(
            [player.current?.filename, player.current?.artworkFilename].compactMap { $0 })
          Task { await library.cleanupCache(keeping: protected) }
        }
    }
  }
}

private struct ReviewPromptTrigger: ViewModifier {
  let player: MusicPlayer
  let scenePhase: ScenePhase
  @Environment(\.requestReview) private var requestReview

  func body(content: Content) -> some View {
    content
      .onChange(of: player.completedTracksCount) {
        promptIfForeground()
      }
      .onChange(of: scenePhase) {
        promptIfForeground()
      }
  }

  private func promptIfForeground() {
    guard scenePhase == .active else { return }
    if ReviewPrompt.consumePromptIfEligible() {
      requestReview()
    }
  }
}
