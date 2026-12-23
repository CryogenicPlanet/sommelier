import AppKit
import SommelierCore

/// Sommelier's three status items: its button, and two dividers that hide everything to their left
/// by growing wider than any display.
@MainActor
final class StatusItems: NSObject {
  static let hiddenDivider = "sommelier.hidden"
  static let alwaysDivider = "sommelier.always"
  private static let expanded: CGFloat = 5000

  var onClick: () -> Void = {}
  var menu: () -> NSMenu = { NSMenu() }

  private let button: NSStatusItem
  private var hidden: NSStatusItem
  private var always: NSStatusItem

  override init() {
    // macOS reads an item's distance from the right edge once, when the item is created. The
    // dividers start at the far left so that nothing is hidden until a layout has been applied.
    button = Self.make(Layout.ownItem, position: 240)
    hidden = Self.make(Self.hiddenDivider, position: 20_000)
    always = Self.make(Self.alwaysDivider, position: 20_001)
    super.init()
    hidden.length = 0
    always.length = 0
    let image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Sommelier")
    button.button?.image = image
    button.button?.target = self
    button.button?.action = #selector(clicked)
    button.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
  }

  private static func make(_ name: String, position: Double) -> NSStatusItem {
    let key = "NSStatusItem Preferred Position \(name)"
    if UserDefaults.standard.object(forKey: key) == nil {
      UserDefaults.standard.set(position, forKey: key)
    }
    return make(name)
  }

  private static func make(_ name: String) -> NSStatusItem {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.autosaveName = name
    item.button?.setAccessibilityIdentifier(name)
    return item
  }

  /// Puts a divider `distance` points from the right end by making it again there. Unlike a drag,
  /// this works among items that macOS isn't drawing because they are behind the notch.
  func place(_ slot: Slot, distance: Double) {
    let name: String
    switch slot {
    case .hiddenDivider: name = Self.hiddenDivider
    case .alwaysDivider: name = Self.alwaysDivider
    case .item: return
    }
    // Removing an item forgets its position, so set the new one afterwards.
    NSStatusBar.system.removeStatusItem(slot == .hiddenDivider ? hidden : always)
    UserDefaults.standard.set(distance, forKey: "NSStatusItem Preferred Position \(name)")
    let item = Self.make(name)
    item.length = 0
    if slot == .hiddenDivider { hidden = item } else { always = item }
  }

  func show(hidden showHidden: Bool, always showAlways: Bool) {
    hidden.length = showHidden ? 0 : Self.expanded
    always.length = showAlways ? 0 : Self.expanded
  }

  /// Where the last click landed, since each display has its own copy of the button. Nil when
  /// Accessibility pressed it, because then the pointer could be anywhere.
  private(set) var clickPoint: NSPoint?

  @objc private func clicked() {
    let event = NSApp.currentEvent
    let mouse = NSEvent.mouseLocation
    let onMenuBar = NSScreen.screens.contains {
      $0.frame.insetBy(dx: 0, dy: -1).contains(mouse) && mouse.y >= $0.frame.maxY - 40
    }
    clickPoint = onMenuBar ? mouse : nil
    guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else {
      return onClick()
    }
    button.menu = menu()
    button.button?.performClick(nil)
    button.menu = nil
  }
}
