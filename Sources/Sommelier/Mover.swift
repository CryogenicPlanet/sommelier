import AppKit

/// Reorders status items with a synthetic Command-drag, the only way macOS 26 offers. It borrows the
/// real pointer, so only call this when someone asked for a move, never to tidy up unprompted.
///
/// The press names the dragged window and the release names the window to land left of. The window
/// server routes by those fields, so the drag needs no travel and takes about 35 ms.
@MainActor
struct Mover {
  enum Outcome: Equatable { case moved, refused, interrupted }

  private let source = CGEventSource(stateID: .hidSystemState)

  init() {
    // By default macOS mutes the real mouse for a moment after each synthetic event.
    let session = CGEventSource(stateID: .combinedSessionState)
    let all: CGEventFilterMask = [
      .permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents,
    ]
    session?.setLocalEventsFilterDuringSuppressionState(
      all, state: .eventSuppressionStateRemoteMouseDrag)
    session?.setLocalEventsFilterDuringSuppressionState(
      all, state: .eventSuppressionStateSuppressionInterval)
    session?.localEventsSuppressionInterval = 0
  }

  func move(_ item: CGWindowID, before target: CGWindowID) async -> Outcome {
    for _ in 0..<3 {
      guard await userIsIdle() else { return .interrupted }
      guard let start = Self.frames([item, target]), let from = start[item], let to = start[target]
      else { return .refused }
      if abs(from.maxX - to.minX) < 2 { return .moved }
      let cursor = CGEvent(source: nil)?.location
      let point = CGPoint(x: to.minX, y: to.midY)
      post(.leftMouseDown, at: point, window: item)
      try? await Task.sleep(for: .milliseconds(20))
      post(.leftMouseUp, at: point, window: target)
      let landed = await poll(for: .milliseconds(250)) {
        guard let now = Self.frames([item, target]), let a = now[item], let b = now[target] else {
          return false
        }
        return abs(a.maxX - b.minX) < 2
      }
      if let cursor { CGWarpMouseCursorPosition(cursor) }
      if landed { return .moved }
      // Never leave a drag half finished.
      post(.leftMouseUp, at: point, window: item)
      try? await Task.sleep(for: .milliseconds(80))
    }
    return .refused
  }

  /// Waits for the hand to leave the mouse, so a drag never fights a real one.
  private func userIsIdle() async -> Bool {
    await poll(for: .seconds(20)) {
      let state = CGEventSourceStateID.hidSystemState
      let quiet = [CGEventType.mouseMoved, .leftMouseDragged, .scrollWheel, .leftMouseUp].allSatisfy
      {
        CGEventSource.secondsSinceLastEventType(state, eventType: $0) > 1
      }
      return quiet && !CGEventSource.buttonState(state, button: .left)
        && NSEvent.modifierFlags
          .isDisjoint(with: [.command, .shift, .option, .control])
    }
  }

  private func post(_ type: CGEventType, at point: CGPoint, window: CGWindowID) {
    guard
      let event = CGEvent(
        mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
    else { return }
    event.flags = type == .leftMouseDown ? .maskCommand : []
    let id = Int64(window)
    event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: id)
    event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: id)
    // 0x33 is the undocumented window number field. Drags are ignored without it.
    if let field = CGEventField(rawValue: 0x33) { event.setIntegerValueField(field, value: id) }
    event.post(tap: .cgSessionEventTap)
  }

  static func frames(_ ids: Set<CGWindowID>) -> [CGWindowID: CGRect]? {
    let found = Window.all().filter { ids.contains($0.id) }
    return found.count == ids.count
      ? Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0.frame) }) : nil
  }
}

/// Checks every 8 ms until `done` or the time is up. For short waits on another process only.
@MainActor
func poll(for limit: Duration, until done: () -> Bool) async -> Bool {
  let deadline = ContinuousClock.now + limit
  while !done() {
    guard ContinuousClock.now < deadline, !Task.isCancelled else { return false }
    try? await Task.sleep(for: .milliseconds(8))
  }
  return true
}
