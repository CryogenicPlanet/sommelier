import AppKit
import Carbon.HIToolbox
import SommelierCore

/// Global mouse and hotkey input. Installs only the monitors the config needs.
@MainActor
final class Input {
  enum Event { case click, scroll, hover, rearranged, elsewhere, hotkey }
  var on: (Event) -> Void = { _ in }
  private var monitors: [Any] = []
  private var hotkey: EventHotKeyRef?
  private var handler: EventHandlerRef?

  func install(_ config: Config) {
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
    monitor(.leftMouseDown) { [weak self] _ in
      self?.on(config.clickToReveal && Self.overEmptyMenuBar() ? .click : .elsewhere)
    }
    monitor(.leftMouseUp) { [weak self] event in
      // The user finished a Command-drag. Sommelier's own drags carry no modifier on release.
      if event.modifierFlags.contains(.command), Self.menuBarScreen() != nil {
        self?.on(.rearranged)
      }
    }
    if config.scrollToReveal {
      monitor(.scrollWheel) { [weak self] event in
        guard abs(event.scrollingDeltaX) + abs(event.scrollingDeltaY) > 4,
          event.momentumPhase.isEmpty,
          Self.menuBarScreen() != nil
        else { return }
        self?.on(.scroll)
      }
    }
    if config.hoverToReveal {
      monitor(.mouseMoved) { [weak self] _ in
        if Self.menuBarScreen() != nil, Self.overEmptyMenuBar() { self?.on(.hover) }
      }
    }
    register(config.hotkey.flatMap(Hotkey.init))
  }

  private func monitor(_ mask: NSEvent.EventTypeMask, _ body: @escaping (NSEvent) -> Void) {
    NSEvent.addGlobalMonitorForEvents(matching: mask, handler: body).map { monitors.append($0) }
  }

  /// The screen whose menu bar the pointer is over.
  static func menuBarScreen() -> NSScreen? {
    let mouse = NSEvent.mouseLocation
    return NSScreen.screens.first {
      let bar = max(24, $0.frame.maxY - $0.visibleFrame.maxY)
      return $0.frame.insetBy(dx: 0, dy: -1).contains(mouse) && mouse.y >= $0.frame.maxY - bar
    }
  }

  /// Over the menu bar, but not over an app menu or a status item.
  static func overEmptyMenuBar() -> Bool {
    guard menuBarScreen() != nil, let point = CGEvent(source: nil)?.location else { return false }
    let onItem = Window.all().contains {
      $0.isStatusItem && $0.onScreen && $0.frame.contains(point)
    }
    guard !onItem, let app = NSWorkspace.shared.frontmostApplication else { return !onItem }
    let menus = Element.app(app.processIdentifier).element(kAXMenuBarAttribute)?.children ?? []
    return !menus.contains { $0.frame?.contains(point) == true }
  }

  private func register(_ key: Hotkey?) {
    if let hotkey { UnregisterEventHotKey(hotkey) }
    hotkey = nil
    guard let key else { return }
    if handler == nil {
      var kind = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      let context = Unmanaged.passUnretained(self).toOpaque()
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, _, context in
          guard let context else { return noErr }
          // The controller owns this object for the life of the process, and Carbon calls on main.
          let input = Unmanaged<Input>.fromOpaque(context)
          MainActor.assumeIsolated { input.takeUnretainedValue().on(.hotkey) }
          return noErr
        }, 1, &kind, context, &handler)
    }
    let flags: [Hotkey.Modifier: Int] = [
      .cmd: cmdKey, .shift: shiftKey, .opt: optionKey, .ctrl: controlKey,
    ]
    let modifiers = key.modifiers.reduce(0) { $0 | (flags[$1] ?? 0) }
    RegisterEventHotKey(
      key.keyCode, UInt32(modifiers), EventHotKeyID(signature: 0x534F_4D4D, id: 1),
      GetApplicationEventTarget(), 0, &hotkey)
  }
}
