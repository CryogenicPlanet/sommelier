import AppKit
import SommelierCore
import SwiftUI

/// What the search panel shows and does. The controller fills it in; the view only reads it.
@MainActor @Observable
final class PanelModel {
  struct Row: Identifiable {
    let info: ItemInfo
    let icon: NSImage
    let isGlyph: Bool
    var id: String { info.id }
  }
  var rows: [Row] = []
  var query = "" {
    didSet {
      // The strip starts with nothing picked; a search starts on its best match.
      selected = query.isEmpty ? -1 : 0
      pointer = NSEvent.mouseLocation
    }
  }
  var selected = -1
  /// Where the pointer was when the results last changed.
  @ObservationIgnored private var pointer = NSPoint.zero

  /// Tiles that appear under a resting pointer report a hover too, which must not steal the
  /// selection from the first result.
  func hovered(_ index: Int) {
    if NSEvent.mouseLocation != pointer { selected = index }
  }

  @ObservationIgnored var open: (ItemInfo) -> Void = { _ in }
  @ObservationIgnored var move: (ItemInfo, SommelierCore.Section) -> Void = { _, _ in }
  @ObservationIgnored var close: () -> Void = {}

  /// With no query, just the hidden section. Always-hidden items appear only when you name them.
  var results: [Row] {
    let text = query.trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { return rows.filter { $0.info.section == .hidden } }
    func score(_ row: Row) -> Int? {
      let name = row.info.name
      if name.range(of: text, options: [.anchored, .caseInsensitive]) != nil { return 0 }
      if name.localizedCaseInsensitiveContains(text) { return 1 }
      return row.info.id.localizedCaseInsensitiveContains(text) ? 2 : nil
    }
    return rows.compactMap { row in score(row).map { (row, $0) } }
      .sorted { ($0.1, $0.0.info.name) < ($1.1, $1.0.info.name) }.prefix(8).map(\.0)
  }
}

struct PanelView: View {
  @Bindable var model: PanelModel
  @FocusState private var focused: Bool
  /// The strip is one row until it would be wider than this many items.
  static let columns = 16
  static let cell: CGFloat = 34
  static let maxWidth = cell * CGFloat(columns) + 16

  private var searching: Bool { !model.query.isEmpty }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        if searching {
          Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(.secondary)
        }
        // Always here to catch typing, but out of sight until there is some.
        TextField("", text: $model.query)
          .textFieldStyle(.plain).font(.system(size: 13)).focused($focused)
          .onSubmit { openSelected() }
          .frame(width: searching ? 200 : 0).opacity(searching ? 1 : 0)
      }
      .padding(.horizontal, searching ? 6 : 0).frame(height: searching ? 24 : 0)
      if model.results.isEmpty {
        Text(searching ? "No matches" : "Nothing is hidden")
          .font(.system(size: 12)).foregroundStyle(.secondary)
          .padding(.horizontal, 6).frame(height: 26)
      } else if searching {
        list.frame(width: 232)
      } else {
        strip
      }
    }
    .padding(.horizontal, 5).padding(.bottom, 4).padding(.top, searching ? 4 : 0)
    .background { Frosted() }
    .overlay {
      RoundedRectangle(cornerRadius: Frosted.radius, style: .continuous)
        .strokeBorder(.primary.opacity(0.12), lineWidth: 1)
    }
    .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
    .onAppear { focused = true }
    .onKeyPress(.downArrow) { step(model.query.isEmpty ? Self.columns : 1) }
    .onKeyPress(.upArrow) { step(model.query.isEmpty ? -Self.columns : -1) }
    .onKeyPress(.rightArrow) { step(1) }
    .onKeyPress(.leftArrow) { step(-1) }
    .onKeyPress(.tab) { step(1) }
    .onKeyPress(.escape) {
      model.close()
      return .handled
    }
  }

  private var strip: some View {
    let columns = min(model.results.count, Self.columns)
    return LazyVGrid(
      columns: Array(repeating: GridItem(.fixed(Self.cell), spacing: 0), count: columns), spacing: 0
    ) { cells { Glyph(row: $0, width: 28).frame(width: Self.cell, height: 26) } }
    .fixedSize()
  }

  private var list: some View {
    VStack(spacing: 0) {
      cells { row in
        HStack(spacing: 8) {
          Glyph(row: row, width: 40).frame(width: 40)
          Text(row.info.name).font(.system(size: 13)).lineLimit(1)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 4).frame(height: 26)
      }
    }
  }

  private func cells(@ViewBuilder _ content: @escaping (PanelModel.Row) -> some View) -> some View {
    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, row in
      Cell(row: row, selected: index == model.selected, model: model) { content(row) }
        .onHover { if $0 { model.hovered(index) } }
    }
  }

  private func step(_ by: Int) -> KeyPress.Result {
    let next = model.selected + by
    if model.results.indices.contains(next) { model.selected = next }
    return .handled
  }

  private func openSelected() {
    guard model.results.indices.contains(model.selected) else { return }
    model.open(model.results[model.selected].info)
  }
}

/// The material native menus use. It stays readable over anything, unlike clear glass.
private struct Frosted: NSViewRepresentable {
  static let radius: CGFloat = 10

  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.material = .popover
    view.blendingMode = .behindWindow
    view.state = .active
    let edge = Self.radius * 2 + 1
    let mask = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
      NSBezierPath(roundedRect: rect, xRadius: Self.radius, yRadius: Self.radius).fill()
      return true
    }
    mask.capInsets = NSEdgeInsets(
      top: Self.radius, left: Self.radius, bottom: Self.radius, right: Self.radius)
    mask.resizingMode = .stretch
    view.maskImage = mask
    return view
  }

  func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A glyph at menu bar size, shrunk only if it is too wide. An app icon stands in, without colour.
private struct Glyph: View {
  let row: PanelModel.Row
  let width: CGFloat

  var body: some View {
    Image(nsImage: row.icon).resizable().scaledToFit()
      .frame(maxWidth: min(row.icon.size.width, width), maxHeight: min(row.icon.size.height, 18))
      .foregroundStyle(.primary).saturation(row.isGlyph ? 1 : 0)
  }
}

private struct Cell<Content: View>: View {
  let row: PanelModel.Row
  let selected: Bool
  let model: PanelModel
  @ViewBuilder let content: Content

  var body: some View {
    Button {
      model.open(row.info)
    } label: {
      content
        .background(.primary.opacity(selected ? 0.15 : 0), in: .rect(cornerRadius: 6))
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(row.info.name)
    .help(
      row.info.spilled
        ? "\(row.info.name): hidden because it does not fit beside the notch" : row.info.name
    )
    .contextMenu {
      if !row.info.pinned {
        ForEach(SommelierCore.Section.allCases, id: \.self) { section in
          Button("\(row.info.wanted == section ? "✓ " : "")\(section.title)") {
            model.move(row.info, section)
          }
        }
      }
    }
  }
}

extension SommelierCore.Section {
  var title: String {
    switch self {
    case .visible: "Visible"
    case .hidden: "Hidden"
    case .alwaysHidden: "Always Hidden"
    }
  }
}

/// A panel that takes the keyboard without activating Sommelier, so the front app stays in front.
private final class KeyPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

@MainActor
final class SearchPanel {
  let model = PanelModel()
  var isOpen: Bool { window?.isVisible == true }
  private var window: KeyPanel?
  private var resign: (any NSObjectProtocol)?

  /// `anchor` is just under the button, in screen coordinates. The panel hangs from it by its right
  /// edge, like a menu, so searching never shifts it.
  func open(at anchor: NSPoint, on screen: NSScreen, query: String) {
    model.query = query
    // Closing one panel while opening another can take the keyboard from the new one.
    if isOpen {
      window?.makeKeyAndOrderFront(nil)
      return
    }
    let host = NSHostingView(rootView: PanelView(model: model))
    host.sizingOptions = [.preferredContentSize]
    let panel = KeyPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.contentView = host
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .popUpMenu
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.isReleasedWhenClosed = false
    // Tall enough for any result count, so typing never moves the window.
    let size = NSSize(width: PanelView.maxWidth + 48, height: 460)
    let right = min(anchor.x + 24, screen.frame.maxX - 6)
    let x = right - size.width + 24
    host.sizingOptions = []
    panel.contentView = NSHostingView(
      rootView: PanelView(model: model).padding(.horizontal, 24).frame(
        width: size.width, height: size.height, alignment: .topTrailing))
    panel.setFrame(
      NSRect(x: x, y: anchor.y - size.height - 4, width: size.width, height: size.height),
      display: true)
    panel.makeKeyAndOrderFront(nil)
    window = panel
    resign = NotificationCenter.default.addObserver(
      forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.model.close() } }
  }

  func close() {
    resign.map(NotificationCenter.default.removeObserver)
    resign = nil
    window?.orderOut(nil)
    window = nil
  }
}

/// Stand-ins for items whose glyph has not been captured.
@MainActor
enum Icons {
  static func image(for item: MenuBarItem) -> NSImage {
    let symbols = [
      "wifi": "wifi", "battery": "battery.100percent", "bluetooth": "wave.3.right",
      "sound": "speaker.wave.2.fill",
      "focusmode": "moon.fill", "display": "sun.max.fill", "nowplaying": "play.circle.fill",
      "screenmirroring": "rectangle.on.rectangle", "clock": "clock.fill",
      "controlcenter": "switch.2",
      "airdrop": "airplayaudio", "keyboardbrightness": "light.max",
    ]
    if item.id.hasPrefix("apple.") {
      let symbol = symbols[String(item.id.dropFirst(6))] ?? "menubar.rectangle"
      let config = NSImage.SymbolConfiguration(pointSize: 22, weight: .regular)
      let image = NSImage(systemSymbolName: symbol, accessibilityDescription: item.name)?
        .withSymbolConfiguration(config)
      image?.isTemplate = true
      if let image { return image }
    }
    return NSRunningApplication(processIdentifier: item.pid)?.icon
      ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: item.name) ?? NSImage()
  }
}
