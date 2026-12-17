#if DEBUG
  import Foundation

  // Synthetic audio is used only by simulator previews and UI tests.
  enum SampleLibrary {
    static func create() throws -> URL {
      let folder = URL.applicationSupportDirectory.appendingPathComponent(
        "Sample music", isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      for (index, name) in ["01 - Slow morning", "02 - A little further", "03 - After the rain"]
        .enumerated()
      {
        let url = folder.appendingPathComponent(name).appendingPathExtension("wav")
        if FileManager.default.fileExists(atPath: url.path) { continue }
        try wave(frequency: Double(220 + index * 110)).write(to: url, options: .atomic)
      }
      return folder
    }

    /// Two tagged albums by one artist, one of them on two discs, and a song without an album.
    static func createAlbums() throws -> URL {
      let folder = URL.applicationSupportDirectory.appendingPathComponent(
        "Sample albums", isDirectory: true)
      let songs: [(path: String, tags: [(String, String)])] = [
        (
          "Harbor/a.wav",
          [("TIT2", "Zenith"), ("TALB", "Harbor"), ("TRCK", "1/2"), ("TYER", "2019")]
        ),
        (
          "Harbor/b.wav",
          [("TIT2", "Anchor"), ("TALB", "Harbor"), ("TRCK", "2/2"), ("TYER", "2019")]
        ),
        ("Tides/CD1/a.wav", [("TIT2", "Low water"), ("TALB", "Tides"), ("TPOS", "1/2")]),
        ("Tides/CD2/a.wav", [("TIT2", "High water"), ("TALB", "Tides"), ("TPOS", "2/2")]),
        ("Single.wav", [("TIT2", "Driftwood")]),
      ]
      for (index, song) in songs.enumerated() {
        let url = folder.appendingPathComponent(song.path)
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try wave(
          frequency: Double(220 + index * 55), tags: song.tags + [("TPE1", "Coastline")]
        ).write(to: url, options: .atomic)
      }
      return folder
    }

    private static func wave(frequency: Double, tags: [(String, String)] = []) -> Data {
      let rate = 22050
      let count = rate * 20
      var data = Data()
      func word<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
      }
      data.append(contentsOf: "RIFF".utf8)
      word(UInt32(36 + count * 2))
      data.append(contentsOf: "WAVEfmt ".utf8)
      word(UInt32(16))
      word(UInt16(1))
      word(UInt16(1))
      word(UInt32(rate))
      word(UInt32(rate * 2))
      word(UInt16(2))
      word(UInt16(16))
      data.append(contentsOf: "data".utf8)
      word(UInt32(count * 2))
      for sample in 0..<count {
        let envelope = min(1, Double(sample) / 2205, Double(count - sample) / 2205)
        word(Int16(sin(Double(sample) * 2 * .pi * frequency / Double(rate)) * 600 * envelope))
      }
      guard !tags.isEmpty else { return data }
      // An ID3v2.3 tag in its own RIFF chunk, as taggers write it.
      func bigEndian(_ value: Int, bits: Int) -> Data {
        Data([24, 16, 8, 0].map { UInt8(value >> ($0 / 8 * bits) & (bits == 7 ? 0x7F : 0xFF)) })
      }
      var frames = Data()
      for (id, text) in tags {
        let content = Data([0]) + Data(text.utf8)
        frames += Data(id.utf8) + bigEndian(content.count, bits: 8) + Data([0, 0]) + content
      }
      if frames.count % 2 == 1 { frames.append(0) }
      data += Data("id3 ".utf8)
      word(UInt32(frames.count + 10))
      data += Data("ID3".utf8) + Data([3, 0, 0]) + bigEndian(frames.count, bits: 7) + frames
      var size = UInt32(data.count - 8).littleEndian
      withUnsafeBytes(of: &size) { data.replaceSubrange(4..<8, with: $0) }
      return data
    }
  }
#endif
