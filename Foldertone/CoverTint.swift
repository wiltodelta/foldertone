import CoreGraphics
import Foundation

/// The color a cover lends to the screens around it. Every shade is asked for by its luminance,
/// so text on it keeps the same contrast whatever the cover is.
struct CoverTint: Equatable, Sendable {
  struct RGB: Equatable, Sendable {
    let red, green, blue: Double
    var luminance: Double {
      func linear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
  }

  let hue: Double
  let saturation: Double

  /// A steady color for music without a cover.
  init(name: String) {
    // Swift's own hash differs between launches.
    let hash = name.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1.value) }
    hue = Double(hash % 24) / 24
    saturation = 0.45
  }

  /// The color that covers the most; a gray or black and white cover gives gray.
  init?(_ image: CGImage) {
    let side = 32
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
          bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
      return true
    }
    guard drawn else { return nil }
    let bins = 24
    var chroma = [Double](repeating: 0, count: bins)
    var saturations = [Double](repeating: 0, count: bins)
    for offset in stride(from: 0, to: pixels.count, by: 4) {
      let red = Double(pixels[offset]) / 255
      let green = Double(pixels[offset + 1]) / 255
      let blue = Double(pixels[offset + 2]) / 255
      let high = max(red, green, blue)
      let range = high - min(red, green, blue)
      guard range > 0.08 else { continue }
      var sector: Double
      if high == red {
        sector = (green - blue) / range
      } else if high == green {
        sector = 2 + (blue - red) / range
      } else {
        sector = 4 + (red - green) / range
      }
      if sector < 0 { sector += 6 }
      let bin = Int((sector / 6 * Double(bins)).rounded()) % bins
      // Capped, so a small bright detail does not outweigh a calm background.
      let weight = min(range, 0.3)
      chroma[bin] += weight
      saturations[bin] += weight * range / (1 - abs(2 * high - range - 1) + 0.001)
    }
    let best = chroma.indices.max { chroma[$0] < chroma[$1] }!
    let isColorful = chroma[best] / Double(side * side) > 0.02
    hue = Double(best) / Double(bins)
    saturation = isColorful ? min(0.7, saturations[best] / chroma[best]) : 0
  }

  /// The shade of this hue with the given relative luminance.
  func shade(luminance: Double) -> RGB {
    var low = 0.0
    var high = 1.0
    for _ in 0..<20 {
      let middle = (low + high) / 2
      if rgb(lightness: middle).luminance < luminance { low = middle } else { high = middle }
    }
    return rgb(lightness: (low + high) / 2)
  }

  private func rgb(lightness: Double) -> RGB {
    let range = saturation * min(lightness, 1 - lightness)
    func channel(_ offset: Double) -> Double {
      let position = (offset + hue * 12).truncatingRemainder(dividingBy: 12)
      return lightness - range * max(-1, min(position - 3, 9 - position, 1))
    }
    return RGB(red: channel(0), green: channel(8), blue: channel(4))
  }
}
