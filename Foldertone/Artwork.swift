import ImageIO
import SwiftUI

/// Covers decoded at the size they are shown, kept while memory allows.
enum ArtworkStore {
  enum Size: Int {
    case row = 168
    case tile = 520
    case full = 768
  }
  private final class Tint {
    let value: CoverTint?
    init(_ value: CoverTint?) { self.value = value }
  }
  nonisolated(unsafe) private static let images: NSCache<NSString, UIImage> = {
    let cache = NSCache<NSString, UIImage>()
    cache.totalCostLimit = 48 * 1024 * 1024
    return cache
  }()
  nonisolated(unsafe) private static let tints = NSCache<NSString, Tint>()

  private static func key(_ filename: String, _ size: Size) -> NSString {
    "\(size.rawValue)/\(filename)" as NSString
  }

  static func cached(_ filename: String?, _ size: Size) -> UIImage? {
    filename.flatMap { images.object(forKey: key($0, size)) }
  }

  static func image(_ filename: String, _ size: Size) async -> UIImage? {
    if let image = cached(filename, size) { return image }
    return await offMain {
      guard !Task.isCancelled, let image = decode(filename, size) else { return nil }
      let cost = image.bytesPerRow * image.height
      let result = UIImage(cgImage: image)
      images.setObject(result, forKey: key(filename, size), cost: cost)
      return result
    }
  }

  static func tint(_ filename: String) async -> CoverTint? {
    if let known = tints.object(forKey: filename as NSString) { return known.value }
    return await offMain {
      let tint = (cached(filename, .row)?.cgImage ?? decode(filename, .row))
        .flatMap(CoverTint.init)
      tints.setObject(Tint(tint), forKey: filename as NSString)
      return tint
    }
  }

  /// Covers of rows that have scrolled away are not decoded.
  private static func offMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
    let task = Task.detached(priority: .userInitiated, operation: work)
    return await withTaskCancellationHandler {
      await task.value
    } onCancel: {
      task.cancel()
    }
  }

  private static func decode(_ filename: String, _ size: Size) -> CGImage? {
    let url = LibraryStorage.directory.appendingPathComponent(filename)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: size.rawValue,
      ] as CFDictionary)
  }
}

extension Color {
  init(_ rgb: CoverTint.RGB) {
    self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
  }
}

extension CoverTint {
  /// Behind text: primary and secondary labels keep at least 4.5:1 in both appearances.
  var background: Color {
    let light = UIColor(Color(shade(luminance: 0.7)))
    let dark = UIColor(Color(shade(luminance: 0.035)))
    return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
  }
}

extension Track {
  /// What its cover stands for: songs of one album share the color and the letters.
  fileprivate var coverLabel: String { album ?? (artist.isEmpty ? title : artist) }
  var placeholderTint: CoverTint { CoverTint(name: coverLabel) }

  /// The first letters of up to two words, skipping numbers such as a track's "01".
  fileprivate var initials: String {
    let words = coverLabel.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }
    return words.filter { $0.first!.isLetter }.prefix(2).map { $0.prefix(1).uppercased() }.joined()
  }
}

/// Reads the color of a song's cover and repaints when the cover changes.
private struct CoverTintReader: ViewModifier {
  let track: Track?
  @Binding var tint: CoverTint?

  func body(content: Content) -> some View {
    content.task(id: track.map { [$0.artworkFilename ?? "", $0.placeholderTint.hue.description] }) {
      var found = track?.placeholderTint
      if let filename = track?.artworkFilename, let cover = await ArtworkStore.tint(filename) {
        found = cover
      }
      guard !Task.isCancelled else { return }
      // The first color is simply there; later ones fade with the song.
      withAnimation(tint == nil ? nil : .easeInOut(duration: 0.5)) { tint = found }
    }
  }
}

/// The cover's color, fading into the app's background well above the bottom of the screen.
private struct CoverBackdrop: View {
  @Environment(\.colorSchemeContrast) private var contrast
  let tint: CoverTint?

  var body: some View {
    ZStack {
      Palette.background
      if let tint, contrast != .increased {
        LinearGradient(
          stops: [
            .init(color: tint.background, location: 0),
            .init(color: tint.background.opacity(0), location: 0.72),
          ], startPoint: .top, endPoint: .bottom)
      }
    }
    .ignoresSafeArea()
  }
}

extension View {
  func readsCoverTint(of track: Track?, into tint: Binding<CoverTint?>) -> some View {
    modifier(CoverTintReader(track: track, tint: tint))
  }
  func coverBackdrop(_ tint: CoverTint?) -> some View { background(CoverBackdrop(tint: tint)) }
}

/// A song's cover, or a tile with the initials of its album in a color of its own.
struct TrackArtwork: View {
  let track: Track?
  var size = ArtworkStore.Size.row
  @State private var loaded: UIImage?

  private var cornerRadius: CGFloat {
    switch size {
    case .row: 10
    case .tile: 14
    case .full: 24
    }
  }

  var body: some View {
    Color.clear
      .overlay {
        if let image = ArtworkStore.cached(track?.artworkFilename, size) ?? loaded {
          Image(uiImage: image).resizable().scaledToFill()
        } else if let track {
          ArtworkTile(track: track)
        }
      }
      .clipShape(.rect(cornerRadius: cornerRadius))
      .accessibilityHidden(true)
      .task(id: track?.artworkFilename) {
        loaded = nil
        guard let filename = track?.artworkFilename else { return }
        let image = await ArtworkStore.image(filename, size)
        if !Task.isCancelled { loaded = image }
      }
  }
}

private struct ArtworkTile: View {
  let track: Track

  var body: some View {
    GeometryReader { geometry in
      let side = min(geometry.size.width, geometry.size.height)
      let tint = track.placeholderTint
      ZStack {
        LinearGradient(
          colors: [Color(tint.shade(luminance: 0.26)), Color(tint.shade(luminance: 0.13))],
          startPoint: .topLeading, endPoint: .bottomTrailing)
        Group {
          if track.initials.isEmpty {
            Image(systemName: "music.note")
          } else {
            Text(verbatim: track.initials)
          }
        }
        .font(.system(size: side * 0.36, weight: .semibold, design: .rounded))
        .foregroundStyle(.white.opacity(0.92))
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
  }
}
