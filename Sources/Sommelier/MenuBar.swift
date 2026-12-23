import AppKit
import SommelierCore

/// A menu bar item as macOS reports it right now.
struct MenuBarItem: Sendable {
  let id: String
  let name: String
  let bundleID: String?
  let pid: pid_t
  var frame: CGRect
  /// Missing when no window matched; such an item can be clicked but not moved.
  let window: CGWindowID?
  let element: Element
  /// The item shows words beside or instead of its icon, such as the next calendar event.
  let hasText: Bool

  var movable: Bool { window != nil && !fixed && id != "apple.audiovideo" }
  /// macOS keeps the clock and Control Center at the right end. The microphone and camera
  /// indicator (`apple.audiovideo`) comes and goes wherever macOS likes.
  var fixed: Bool { id == "apple.clock" || id == "apple.controlcenter" }
}

/// `AXUIElement` is an immutable reference that every AX call accepts from any thread.
struct Element: @unchecked Sendable {
  let raw: AXUIElement

  func value(_ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(raw, name as CFString, &result) == .success ? result : nil
  }

  func string(_ name: String) -> String? {
    (value(name) as? String).flatMap { $0.isEmpty ? nil : $0 }
  }

  func element(_ name: String) -> Element? {
    guard let value = value(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    // The type ID check above makes this cast safe; Swift has no conditional cast for CF types.
    return Element(raw: value as! AXUIElement)
  }

  var children: [Element] {
    (value(kAXChildrenAttribute) as? [AXUIElement] ?? []).map(Element.init)
  }

  var frame: CGRect? {
    guard let position = value(kAXPositionAttribute), let size = value(kAXSizeAttribute),
      CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
    else { return nil }
    var rect = CGRect.zero
    // Checked above, as in `element`.
    AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin)
    AXValueGetValue(size as! AXValue, .cgSize, &rect.size)
    return rect
  }

  /// Blocks while some apps track their menu, so call it off the main thread.
  func perform(_ action: String) -> Bool {
    let error = AXUIElementPerformAction(raw, action as CFString)
    // An app that is busy showing its menu times out, which still means it opened.
    return error == .success || error == .cannotComplete
  }

  static func app(_ pid: pid_t) -> Element {
    let raw = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(raw, 0.25)
    return Element(raw: raw)
  }
}

struct Window: Sendable {
  let id: CGWindowID
  let layer: Int
  let frame: CGRect
  let onScreen: Bool

  static let statusLayer = 25
  static let menuLayer = 101

  /// Needs no permission: names are the only protected field, and nothing here reads them.
  static func all() -> [Window] {
    let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { info in
      guard let layer = info[kCGWindowLayer as String] as? Int,
        (statusLayer...menuLayer).contains(layer),
        let id = info[kCGWindowNumber as String] as? CGWindowID,
        let bounds = info[kCGWindowBounds as String] as? [String: Any],
        let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
      else { return nil }
      return Window(
        id: id, layer: layer, frame: frame,
        onScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }
  }

  struct Place: Hashable {
    let id: CGWindowID
    let x: CGFloat
  }
  var place: Place { Place(id: id, x: frame.minX) }

  /// Status item slots, as opposed to popovers on the same layer.
  var isStatusItem: Bool { layer == Self.statusLayer && frame.height < 60 && frame.minY < 60 }
}

enum Scanner {
  struct App: Sendable {
    let pid: pid_t
    let bundleID: String?
    let name: String
  }

  @MainActor static func runningApps() -> [App] {
    NSWorkspace.shared.runningApplications.map {
      App(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier, name: $0.localizedName ?? "?")
    }
  }

  /// Asks every app for its status items, in parallel, off the main thread. Left to right.
  ///
  /// Accessibility and the window server are read separately, and an app can report its old
  /// position for a moment after a move. A scan counts when the windows held still and every item
  /// found its window. Some items never do, so settle for the last scan after a few tries.
  static func scan(_ apps: [App]) async -> [MenuBarItem] {
    var before = Window.all().filter(\.isStatusItem)
    var items: [MenuBarItem] = []
    for _ in 0..<6 {
      let found = await read(apps)
      let after = Window.all().filter(\.isStatusItem)
      items = match(found, after)
      let still = Set(before.map(\.place)) == Set(after.map(\.place))
      if still, items.allSatisfy({ $0.window != nil }) { break }
      before = after
      try? await Task.sleep(for: .milliseconds(60))
    }
    return items
  }

  private static func read(_ apps: [App]) async -> [Raw] {
    let found = await withTaskGroup(of: [Raw].self) { group in
      for app in apps { group.addTask { await blocking { raw(app) } } }
      return await group.reduce(into: [Raw]()) { $0 += $1 }
    }
    return found.sorted { $0.frame.minX < $1.frame.minX }
  }

  private struct Raw: Sendable {
    let id: String
    let name: String
    let app: App
    let frame: CGRect
    let element: Element
    let hasText: Bool
  }

  /// A busy app can miss the short timeout, which must not look like having no items.
  private static func extras(_ pid: pid_t) -> Element? {
    let app = Element.app(pid)
    var value: CFTypeRef?
    let error = AXUIElementCopyAttributeValue(app.raw, "AXExtrasMenuBar" as CFString, &value)
    guard error == .cannotComplete else { return app.element("AXExtrasMenuBar") }
    AXUIElementSetMessagingTimeout(app.raw, 1.5)
    return app.element("AXExtrasMenuBar")
  }

  private static func raw(_ app: App) -> [Raw] {
    guard let bar = extras(app.pid) else { return [] }
    let children = bar.children.compactMap { child in
      child.frame.flatMap { $0.width > 0 ? (element: child, frame: $0) : nil }
    }
    return children.enumerated().map { index, child in
      let identifier = child.element.string(kAXIdentifierAttribute)
      let label =
        child.element.string(kAXDescriptionAttribute) ?? child.element.string(kAXTitleAttribute)
      let system = app.bundleID == "com.apple.controlcenter"
      let base = app.bundleID ?? app.name
      let id: String
      if let identifier, identifier.hasPrefix("com.apple.menuextra.") {
        id = "apple." + identifier.dropFirst("com.apple.menuextra.".count)
      } else if app.pid == getpid(), let identifier {
        id = identifier
      } else {
        // One item per app is the norm, and its ID should not depend on anything that changes.
        id = children.count == 1 ? base : "\(base)#\(identifier ?? String(index))"
      }
      // Apple appends live state, as in "Wi-Fi, connected, 3 bars".
      let short = system ? label?.split(separator: ",").first.map(String.init) : label
      let name = system || children.count > 1 ? (short ?? identifier ?? app.name) : app.name
      return Raw(
        id: id, name: name, app: app, frame: child.frame, element: child.element,
        hasText: child.element.string(kAXTitleAttribute) != nil)
    }
  }

  /// Accessibility knows whose item it is and the window server knows its ID. They agree on the
  /// centre. Each display has its own set of windows; the reported frames follow the active one.
  private static func match(_ items: [Raw], _ windows: [Window]) -> [MenuBarItem] {
    var seen = Set<String>()
    return items.compactMap { item in
      guard seen.insert(item.id).inserted else { return nil }
      let window = windows.min { distance($0, item.frame) < distance($1, item.frame) }
      let matched = window.flatMap { distance($0, item.frame) <= 6 ? $0 : nil }
      return MenuBarItem(
        id: item.id, name: item.name, bundleID: item.app.bundleID, pid: item.app.pid,
        frame: matched?.frame ?? item.frame, window: matched?.id, element: item.element,
        hasText: item.hasText)
    }
  }

  private static func distance(_ window: Window, _ frame: CGRect) -> Double {
    abs(window.frame.midX - frame.midX) + abs(window.frame.minY - frame.minY) / 4
  }
}

/// Runs blocking calls on GCD so they never occupy Swift's cooperative threads.
func blocking<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
  await withCheckedContinuation { continuation in
    DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
  }
}
