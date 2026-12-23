// Draws the app icon. Run `swift Tools/Icon.swift` from the repo root to rebuild Assets/Sommelier.icns.
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func fill(_ context: CGContext, _ path: CGPath, _ top: CGColor, _ bottom: CGColor) {
  let box = path.boundingBox
  context.saveGState()
  context.addPath(path)
  context.clip()
  if let gradient = CGGradient(colorsSpace: nil, colors: [top, bottom] as CFArray, locations: nil) {
    context.drawLinearGradient(
      gradient, start: CGPoint(x: box.midX, y: box.maxY), end: CGPoint(x: box.midX, y: box.minY),
      options: [])
  }
  context.restoreGState()
}

/// On a 1024 canvas with macOS's standard 100 point margin.
func draw(_ context: CGContext) {
  let plate = CGPath(
    roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186,
    cornerHeight: 186, transform: nil)
  context.saveGState()
  context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0.35))
  context.addPath(plate)
  context.setFillColor(color(0x3A0D1C))
  context.fillPath()
  context.restoreGState()
  fill(context, plate, color(0x7A1F3D), color(0x2B0815))

  // The bowl: wide in the middle, a little narrower at the rim.
  let bowl = CGMutablePath()
  bowl.move(to: CGPoint(x: 352, y: 790))
  bowl.addCurve(
    to: CGPoint(x: 512, y: 432), control1: CGPoint(x: 300, y: 600),
    control2: CGPoint(x: 356, y: 432))
  bowl.addCurve(
    to: CGPoint(x: 672, y: 790), control1: CGPoint(x: 668, y: 432),
    control2: CGPoint(x: 724, y: 600))
  bowl.closeSubpath()
  fill(context, bowl, color(0xFFFFFF, 0.30), color(0xFFFFFF, 0.16))

  context.saveGState()
  context.addPath(bowl)
  context.clip()
  fill(
    context, CGPath(rect: CGRect(x: 280, y: 420, width: 464, height: 226), transform: nil),
    color(0xFF5C7A), color(0xC4183F))
  context.restoreGState()

  // Three dots in the wine: the items it keeps for you.
  context.setFillColor(color(0xFFFFFF))
  for x in [428.0, 512, 596] {
    context.fillEllipse(in: CGRect(x: x - 23, y: 558 - 23, width: 46, height: 46))
  }

  context.setStrokeColor(color(0xFFF4EE))
  context.setLineWidth(30)
  context.setLineCap(.round)
  context.setLineJoin(.round)
  context.addPath(bowl)
  context.strokePath()
  context.move(to: CGPoint(x: 512, y: 430))
  context.addLine(to: CGPoint(x: 512, y: 240))
  context.move(to: CGPoint(x: 396, y: 236))
  context.addLine(to: CGPoint(x: 628, y: 236))
  context.strokePath()
}

func png(_ size: Int) -> Data? {
  let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  context?.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
  context.map(draw)
  return context?.makeImage().flatMap {
    NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
  }
}

let set = FileManager.default.temporaryDirectory.appending(path: "Sommelier-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  try png(size)?.write(to: set.appending(path: "icon_\(size)x\(size).png"))
  try png(size * 2)?.write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Assets/Sommelier.icns"]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
