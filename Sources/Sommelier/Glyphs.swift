import AppKit
import SommelierCore

/// Pictures of status items as they look in the menu bar.
///
/// macOS keeps no pixels for an item that is off screen, so each glyph is captured while its item
/// is showing and kept on disk. This is the only thing that needs Screen Recording; without it the
/// panel falls back to grey app icons.
@MainActor
final class Glyphs {
  private var images: [String: NSImage] = [:]

  static var allowed: Bool { CGPreflightScreenCaptureAccess() }

  func image(for item: MenuBarItem) -> NSImage? {
    if let image = images[item.id] { return image }
    guard let image = NSImage(contentsOf: Self.file(item.id)) else { return nil }
    return remember(image, item.id)
  }

  /// Captures every item that is on screen now. About 12 ms each, off the main thread.
  func capture(_ items: [MenuBarItem]) async {
    guard Self.allowed else { return }
    let shown = Set(Window.all().filter { $0.onScreen && $0.frame.minX > -500 }.map(\.id))
    let targets = items.compactMap { item in
      item.window.flatMap { shown.contains($0) ? (id: item.id, window: $0) : nil }
    }
    let taken = await blocking {
      targets.compactMap { target in
        Self.snapshot(target.window).flatMap(Self.clean).map { (id: target.id, png: $0) }
      }
    }
    try? FileManager.default.createDirectory(at: Paths.glyphs, withIntermediateDirectories: true)
    for (id, png) in taken {
      try? png.write(to: Self.file(id), options: .atomic)
      if let image = NSImage(data: png) { _ = remember(image, id) }
    }
  }

  private func remember(_ image: NSImage, _ id: String) -> NSImage {
    let pixels = image.representations.first
    // Captures are at the display's scale. Menu bar glyphs are drawn for 2x.
    image.size = NSSize(
      width: Double(pixels?.pixelsWide ?? 0) / 2, height: Double(pixels?.pixelsHigh ?? 0) / 2)
    // `clean` writes single-colour glyphs in pure black, which marks them as safe to recolour.
    image.isTemplate = Self.isBlack(image)
    images[id] = image
    return image
  }

  private nonisolated static func file(_ id: String) -> URL {
    Paths.glyphs.appending(path: id.replacing("/", with: "_") + ".png")
  }

  // MARK: Pixels

  private typealias CreateImage =
    @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<
      CGImage
    >?

  /// `CGWindowListCreateImage` still works but left the SDK, so look it up by name. Its official
  /// replacement takes several times longer and cannot capture a status item on its own.
  private nonisolated static func snapshot(_ window: CGWindowID) -> CGImage? {
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)
    guard let symbol = dlsym(everywhere, "CGWindowListCreateImage") else { return nil }
    let create = unsafeBitCast(symbol, to: CreateImage.self)
    let onlyThisWindow: UInt32 = 1 << 3
    let tightAndSharp: UInt32 = 1 | 1 << 3
    return create(.null, onlyThisWindow, window, tightAndSharp)?.takeRetainedValue()
  }

  private struct Bitmap {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    init?(_ image: CGImage) {
      (width, height) = (image.width, image.height)
      bytes = [UInt8](repeating: 0, count: width * height * 4)
      let size = CGRect(x: 0, y: 0, width: width, height: height)
      let drawn = bytes.withUnsafeMutableBytes { buffer in
        Self.context(buffer.baseAddress, Int(size.width), Int(size.height)).map {
          $0.draw(image, in: size)
        } != nil
      }
      guard drawn else { return nil }
    }

    static func context(_ data: UnsafeMutableRawPointer?, _ width: Int, _ height: Int) -> CGContext?
    {
      CGColorSpace(name: CGColorSpace.sRGB).flatMap {
        CGContext(
          data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: $0, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      }
    }

    mutating func image() -> CGImage? {
      let (width, height) = (width, height)
      return bytes.withUnsafeMutableBytes {
        Self.context($0.baseAddress, width, height)?.makeImage()
      }
    }
  }

  /// Trims the empty margin. A glyph with no real colour becomes black with its brightness as
  /// opacity, so it can take the panel's text colour and loses the dimming of an inactive display.
  private nonisolated static func clean(_ image: CGImage) -> Data? {
    guard var bitmap = Bitmap(image) else { return nil }
    let (width, height) = (bitmap.width, bitmap.height)
    let solid = (0..<width * height).filter { bitmap.bytes[$0 * 4 + 3] > 24 }
    guard let left = solid.map({ $0 % width }).min(), let right = solid.map({ $0 % width }).max(),
      let top = solid.first.map({ $0 / width }), let bottom = solid.last.map({ $0 / width })
    else { return nil }

    func channels(_ pixel: Int) -> (low: Int, high: Int, alpha: Int) {
      let rgb = bitmap.bytes[pixel * 4..<pixel * 4 + 3].map(Int.init)
      return (rgb.min() ?? 0, rgb.max() ?? 0, Int(bitmap.bytes[pixel * 4 + 3]))
    }
    let coloured = solid.count { pixel in
      let c = channels(pixel)
      return (c.high - c.low) * 255 / c.alpha > 50
    }
    if coloured * 30 < solid.count {
      let bright = solid.count { channels($0).high * 2 > channels($0).alpha } * 2 > solid.count
      let strength = (0..<width * height).map { pixel in
        let c = channels(pixel)
        return bright ? c.high : c.alpha - c.high
      }
      let peak = max(strength.max() ?? 1, 1)
      for pixel in strength.indices {
        bitmap.bytes.replaceSubrange(pixel * 4..<pixel * 4 + 3, with: [0, 0, 0])
        bitmap.bytes[pixel * 4 + 3] = UInt8(max(0, strength[pixel]) * 255 / peak)
      }
    }
    let box = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    return bitmap.image()?.cropping(to: box).flatMap {
      NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
    }
  }

  private static func isBlack(_ image: NSImage) -> Bool {
    guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let bitmap = Bitmap(source)
    else { return false }
    return stride(from: 0, to: bitmap.bytes.count, by: 4).allSatisfy {
      bitmap.bytes[$0] < 3 && bitmap.bytes[$0 + 1] < 3 && bitmap.bytes[$0 + 2] < 3
    }
  }
}
