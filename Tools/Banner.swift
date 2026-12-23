// Draws the README picture. Run `swift Tools/Banner.swift` from the repo root to rebuild Assets/menu-bar.png.
import AppKit
import SwiftUI

struct MenuBar: View {
  let caption: String
  let symbols: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(caption).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.65))
      HStack(spacing: 17) {
        Image(systemName: "apple.logo")
        Text("Finder").fontWeight(.bold)
        Text("File")
        Text("Edit")
        Text("View")
        Spacer()
        ForEach(symbols, id: \.self) { Image(systemName: $0) }
        Image(systemName: "switch.2")
        Text("Wed 9:41").fixedSize()
      }
      .font(.system(size: 14))
      .foregroundStyle(.white)
      .padding(.horizontal, 16)
      .frame(height: 36)
      .background(.black.opacity(0.38), in: .rect(cornerRadius: 9))
    }
  }
}

struct Banner: View {
  static let kept = ["gauge.with.dots.needle.50percent", "battery.75percent", "wifi"]
  static let rest = [
    "cloud", "shippingbox", "music.note", "bubble.left", "display", "paperclip", "keyboard",
    "network", "calendar", "moon", "mic", "bell",
  ]

  var body: some View {
    VStack(spacing: 26) {
      MenuBar(caption: "Before", symbols: Self.rest + Self.kept)
      MenuBar(caption: "With Sommelier", symbols: Self.kept + ["ellipsis"])
    }
    .padding(36)
    .frame(width: 960)
    .background(
      LinearGradient(
        colors: [
          Color(red: 0.55, green: 0.15, blue: 0.28), Color(red: 0.17, green: 0.03, blue: 0.08),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing),
      in: .rect(cornerRadius: 20))
  }
}

try MainActor.assumeIsolated {
  let renderer = ImageRenderer(content: Banner())
  renderer.scale = 2
  guard let image = renderer.cgImage,
    let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  else { exit(1) }
  try data.write(to: URL(filePath: "Assets/menu-bar.png"))
}
