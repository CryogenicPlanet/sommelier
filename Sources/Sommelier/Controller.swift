import AppKit
import ServiceManagement
import SommelierCore
import SystemConfiguration

/// Ties the pieces together. All state lives here, on the main actor.
@MainActor
final class Controller {
  /// What the menu bar is showing. `resting` means hidden, or shown where a large display has room.
  enum State: Equatable {
    case needsPermission
    case starting
    case arranging
    case resting
    case revealed(always: Bool)

    var name: String {
      switch self {
      case .needsPermission: "needsPermission"
      case .starting: "starting"
      case .arranging: "arranging"
      case .resting: "hidden"
      case .revealed: "revealed"
      }
    }
  }

  private let store = ConfigStore()
  private let server = Server()
  private let status = StatusItems()
  private let input = Input()
  private let panel = SearchPanel()
  private let mover = Mover()
  private let glyphs = Glyphs()
  /// Items whose glyph was looked for this session, so one that never shows is not chased.
  private var glyphsTried = Set<String>()
  private var state = State.starting
  private var items: [MenuBarItem] = []
  /// Status item windows as of the last scan, and as of the last time they were arranged.
  private var windows = Set<CGWindowID>()
  private var arrangedWindows = Set<CGWindowID>()
  /// Slots that refused to move, by window. A new window gets a fresh try.
  private var stuck: [Slot: CGWindowID] = [:]
  /// Recent drags, to notice an item that something else keeps putting back.
  private var drags: [(slot: Slot, at: ContinuousClock.Instant)] = []
  /// Popovers that were already open when items were revealed, such as a call's controls.
  private var openBefore = Set<CGWindowID>()
  private var rehide: Task<Void, Never>?
  private var refresh: Task<Void, Never>?
  private var arranging: Task<[String], Never>?
  private var upkeep: Task<Void, Never>?
  private var observers: [any NSObjectProtocol] = []

  // MARK: Lifecycle

  func start() -> Bool {
    server.handle = { [weak self] in await self?.handle($0) ?? Reply() }
    guard server.start() else { return false }
    store.onChange = { [weak self] in self?.configChanged() }
    store.start()
    status.onClick = { [weak self] in
      guard let self else { return }
      buttonClicked()
    }
    status.menu = { [weak self] in self?.contextMenu() ?? NSMenu() }
    panel.model.open = { [weak self] info in Task { await self?.click(info.id, right: false) } }
    panel.model.move = { [weak self] info, section in
      Task { await self?.assign(info.id, section, drag: true) }
    }
    panel.model.close = { [weak self] in self?.closePanel() }
    input.on = { [weak self] in self?.received($0) }
    observe()
    Task { await begin() }
    return true
  }

  func stop() {
    status.show(hidden: true, always: true)
    server.stop()
  }

  private func begin() async {
    let key = "AXTrustedCheckOptionPrompt"
    if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) {
      state = .needsPermission
      while !AXIsProcessTrusted() { try? await Task.sleep(for: .seconds(2)) }
    }
    // Optional, and macOS only ever asks once.
    if !Glyphs.allowed { CGRequestScreenCaptureAccess() }
    input.install(store.config)
    watchForChanges()
    await arrange()
  }

  private func observe() {
    let workspace = NSWorkspace.shared.notificationCenter
    func on(
      _ center: NotificationCenter, _ name: Notification.Name,
      _ body: @escaping @MainActor () -> Void
    ) {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { _ in
          MainActor.assumeIsolated(body)
        })
    }
    // Apps add their items a little after launching, some much later than others.
    on(workspace, NSWorkspace.didLaunchApplicationNotification) { [weak self] in
      self?.rescan(after: [1, 4])
    }
    on(workspace, NSWorkspace.didTerminateApplicationNotification) { [weak self] in
      self?.rescan(after: [1])
    }
    on(workspace, NSWorkspace.didWakeNotification) { [weak self] in self?.rescan(after: [3]) }
    on(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
      self?.rescan(after: [2])
    }
    on(workspace, NSWorkspace.didActivateApplicationNotification) { [weak self] in self?.rest() }
    on(workspace, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in self?.rest() }
  }

  /// Only does work when the set of status item windows changed since the last scan.
  private func rescan(after delays: [Double]) {
    refresh?.cancel()
    refresh = Task {
      for delay in delays {
        try? await Task.sleep(for: .seconds(delay))
        guard !Task.isCancelled, AXIsProcessTrusted() else { return }
        if statusWindows() != arrangedWindows { await arrange() }
      }
      if case .resting = state { status.show(hidden: restsOpen, always: false) }
    }
  }

  private func statusWindows() -> Set<CGWindowID> {
    Set(Window.all().filter(\.isStatusItem).map(\.id))
  }

  private func configChanged() {
    server.publish("config", snapshot())
    guard store.failure == nil, AXIsProcessTrusted() else { return }
    input.install(store.config)
    watchForChanges()
    forgetFailures()
    Task { await arrange() }
  }

  // MARK: Arranging

  private func forgetFailures() {
    stuck = [:]
    drags = []
  }

  /// `known` asks only the apps that had items last time, for a quick look in mid-arrangement.
  private func scan(known: Bool = false) async {
    let pids = Set(items.map(\.pid))
    let apps = Scanner.runningApps().filter { !known || pids.contains($0.pid) }
    items = await Scanner.scan(apps)
    windows = statusWindows()
  }

  /// Positions change on every reveal and hide. The order does not, so there is no need to rescan.
  private func refreshFrames() {
    let frames = Dictionary(uniqueKeysWithValues: Window.all().map { ($0.id, $0.frame) })
    items = items.map { item in
      var next = item
      next.frame = item.window.flatMap { frames[$0] } ?? item.frame
      return next
    }
  }

  private var slots: [Slot] {
    items.compactMap { item in
      switch item.id {
      case StatusItems.hiddenDivider: .hiddenDivider
      case StatusItems.alwaysDivider: .alwaysDivider
      default: item.movable ? .item(item.id) : nil
      }
    }
  }

  private func window(of slot: Slot) -> CGWindowID? {
    let id =
      switch slot {
      case .item(let id): id
      case .hiddenDivider: StatusItems.hiddenDivider
      case .alwaysDivider: StatusItems.alwaysDivider
      }
    return items.first { $0.id == id }?.window
  }

  private let host =
    (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? ProcessInfo.processInfo.hostName

  /// The file's config with the rules that hold right now.
  private var config: Config {
    store.config.resolved(
      in: .init(
        host: host,
        external: NSScreen.screens.contains { screen in
          let id =
            screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
          return id.map { CGDisplayIsBuiltin($0) == 0 } ?? false
        },
        itemsWithText: Set(items.filter(\.hasText).map(\.id))))
  }

  /// macOS sends nothing when a running app adds an item, or when an item's text changes. Compare
  /// window IDs every 10 seconds, which costs about a millisecond, and ask only the items named
  /// in `textIn` rules for their text.
  private func watchForChanges() {
    upkeep?.cancel()
    let ids = Set(store.config.rules.compactMap(\.when.textIn))
    upkeep = Task {
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(10), tolerance: .seconds(3))
        guard state == .resting, !panel.isOpen else { continue }
        var changed = statusWindows() != arrangedWindows || !plan(drag: false).isEmpty
        for item in items where ids.contains(item.id) {
          let element = item.element
          let hasText = await blocking { element.string(kAXTitleAttribute) != nil }
          changed = changed || hasText != item.hasText
        }
        if changed, !Task.isCancelled, state == .resting { await arrange() }
      }
    }
  }

  /// Points for movable visible items beside the notch of the tightest attached display.
  private var notchRoom: Double? {
    let room = NSScreen.screens.compactMap { $0.auxiliaryTopRightArea?.width }.min()
    let taken = items.filter(\.fixed).reduce(0) { $0 + $1.frame.width }
    // The two dividers keep about 16 points each even when collapsed.
    return room.map { Double($0 - taken - 40) }
  }

  /// Visible items that do not fit in `notchRoom`.
  private var overflow: Set<String> {
    guard store.config.fitNotch, let room = notchRoom else { return [] }
    let widths = Dictionary(items.map { ($0.id, Double($0.frame.width)) }) { first, _ in first }
    return Layout.overflow(slots, widths: widths, budget: room, config: config)
  }

  /// Without `drag`, only the dividers move, which never touches the mouse.
  private func plan(drag: Bool) -> [Move] {
    let current = slots
    guard current.contains(.hiddenDivider), current.contains(.alwaysDivider) else { return [] }
    // Pinned items sit at the right end; the leftmost of them bounds the last slot.
    guard let anchor = items.first(where: { $0.fixed && $0.window != nil }) else { return [] }
    let moves =
      drag
      ? Layout.plan(
        from: current, to: Layout.desired(current, config: config, overflow: overflow),
        anchor: .item(anchor.id))
      : Layout.dividerMoves(
        current, config: config, overflow: overflow, anchor: .item(anchor.id))
    return moves.filter { stuck[$0.slot] == nil || stuck[$0.slot] != window(of: $0.slot) }
  }

  /// Makes the menu bar match the config, as far as the dividers alone can unless `drag` is set.
  /// Only pass `drag` when someone asked for a move: it borrows the real pointer. Calls made while one is running share its result, then
  /// run once more if the config moved on. Returns the slots it moved.
  @discardableResult
  private func arrange(drag: Bool = false) async -> [String] {
    if let arranging { _ = await arranging.value }
    if let arranging {
      let moved = await arranging.value
      if !drag { return moved }
    }
    let task = Task { await arrangeNow(drag: drag) }
    arranging = task
    let moved = await task.value
    arranging = nil
    return moved
  }

  private func arrangeNow(drag: Bool) async -> [String] {
    // An expanded bar stays expanded when an app comes or goes.
    let keep = if case .revealed = state, rehide == nil { state } else { State.resting }
    await scan()
    var moved: [String] = []
    if !plan(drag: drag).isEmpty {
      set(.arranging)
      // Dragging works on items that are on screen, so open both dividers first.
      await openBar()
      // Dragging can nudge a neighbour, so check the result and allow one more pass.
      passes: for _ in 0..<2 {
        await scan(known: true)
        let moves = plan(drag: drag)
        if moves.isEmpty { break }
        for move in moves {
          if move.slot == .hiddenDivider || move.slot == .alwaysDivider {
            await placeDivider(move)
            moved.append(label(move.slot))
            if keepsReturning(move.slot) { stuck[move.slot] = window(of: move.slot) }
            continue
          }
          guard drag else { continue }
          guard let item = window(of: move.slot), let before = window(of: move.before) else {
            continue
          }
          let drawn = drawnWindows(item, before)
          switch await mover.move(drawn.item, before: drawn.before) {
          case .moved:
            moved.append(label(move.slot))
            if keepsReturning(move.slot) { stuck[move.slot] = item }
          case .refused:
            // An item that isn't drawn keeps its old frame, so ask Accessibility before giving up.
            await scan(known: true)
            if isInPlace(move) {
              moved.append(label(move.slot))
            } else {
              stuck[move.slot] = item
            }
          case .interrupted: break passes
          }
        }
      }
      await scan(known: true)
    }
    await captureMissingGlyphs()
    arrangedWindows = windows
    set(keep)
    server.publish("items", snapshot())
    return moved
  }

  private func isInPlace(_ move: Move) -> Bool {
    let order = slots
    guard let index = order.firstIndex(of: move.slot) else { return false }
    let next = order.dropFirst(index + 1).first
    return next == move.before || (next == nil && !order.contains(move.before))
  }

  private func placeDivider(_ move: Move) async {
    refreshFrames()
    guard let edge = rightEdge,
      let target = items.first(where: { $0.window == window(of: move.before) })
    else { return }
    // One point right of the neighbour's own edge, so the two can't tie.
    status.place(move.slot, distance: edge - target.frame.minX - 1)
    let name = label(move.slot)
    try? await Task.sleep(for: .milliseconds(120))
    await scan(known: true)
    if !items.contains(where: { $0.id == name }) { await scan(known: true) }
  }

  /// The right end of the menu bar that the items' frames describe.
  private var rightEdge: Double? {
    items.first { $0.id == "apple.clock" }.flatMap { clock in
      NSScreen.screens.first { $0.frame.minX...$0.frame.maxX ~= clock.frame.midX }
    }.map { $0.frame.maxX }
  }

  /// macOS doesn't draw items that are behind the notch, and a drag needs both ends drawn. Another
  /// display has its own window for each item, at the same distance from the right.
  private func drawnWindows(_ item: CGWindowID, _ before: CGWindowID)
    -> (item: CGWindowID, before: CGWindowID)
  {
    let all = Window.all().filter(\.isStatusItem)
    guard let edge = rightEdge, let a = all.first(where: { $0.id == item }),
      let b = all.first(where: { $0.id == before }), !(a.onScreen && b.onScreen)
    else { return (item, before) }
    let pairs = NSScreen.screens.compactMap { screen -> (CGWindowID, CGWindowID)? in
      func twin(_ window: Window) -> CGWindowID? {
        all.first {
          $0.onScreen && screen.frame.minX...screen.frame.maxX ~= $0.frame.midX
            && abs((screen.frame.maxX - $0.frame.maxX) - (edge - window.frame.maxX)) < 2
            && abs($0.frame.width - window.frame.width) < 1
        }?.id
      }
      guard let x = twin(a), let y = twin(b) else { return nil }
      return (x, y)
    }
    return pairs.first ?? (item, before)
  }

  /// Opens the bar for a moment the first time an item turns up, to see what it looks like.
  private func captureMissingGlyphs() async {
    let missing = items.filter {
      $0.movable && !glyphsTried.contains($0.id) && glyphs.image(for: $0) == nil
    }
    guard Glyphs.allowed, !missing.isEmpty else { return }
    glyphsTried.formUnion(missing.map(\.id))
    set(.arranging)
    await openBar()
    try? await Task.sleep(for: .milliseconds(150))
    await glyphs.capture(items)
  }

  /// Collapses both dividers and waits for the items to arrive.
  private func openBar() async {
    status.show(hidden: true, always: true)
    _ = await poll(for: .seconds(1)) {
      !Window.all().contains { $0.isStatusItem && $0.frame.width > 4000 }
    }
  }

  /// Dragging the same item for the third time in two minutes means macOS or its app disagrees.
  /// Give up on it until the config changes, rather than fight and twitch the pointer.
  private func keepsReturning(_ slot: Slot) -> Bool {
    drags = drags.filter { $0.at > .now - .seconds(120) } + [(slot, .now)]
    return drags.count { $0.slot == slot } >= 3
  }

  private func label(_ slot: Slot) -> String {
    switch slot {
    case .item(let id): id
    case .hiddenDivider: StatusItems.hiddenDivider
    case .alwaysDivider: StatusItems.alwaysDivider
    }
  }

  // MARK: Showing and hiding

  /// Whether hidden items stay on show here: the active display has no notch and has room for them.
  private var restsOpen: Bool {
    guard store.config.showAllOnLargeDisplays, let screen = NSScreen.main,
      screen.auxiliaryTopRightArea == nil
    else { return false }
    let current = slots
    let always = current.firstIndex(of: .alwaysDivider) ?? 0
    let shown = Set(current[always...].map(label))
    let width = items.filter { !$0.movable || shown.contains($0.id) }.filter {
      $0.frame.width < 4000
    }
    .reduce(0) { $0 + $1.frame.width }
    return width < screen.frame.width * 0.6
  }

  private func set(_ next: State) {
    rehide?.cancel()
    let changed = state != next
    state = next
    switch next {
    case .resting: status.show(hidden: restsOpen, always: false)
    case .revealed(let always): status.show(hidden: true, always: always)
    case .arranging, .starting, .needsPermission: status.show(hidden: true, always: true)
    }
    if changed { server.publish(next.name, snapshot()) }
  }

  /// Goes back to resting, unless something more important is happening.
  private func rest() {
    switch state {
    case .resting: status.show(hidden: restsOpen, always: false)
    case .revealed:
      if rehide != nil {
        scheduleRehide(after: 0.3)
      } else if usesPanel(NSScreen.main) {
        // Expanded on the large display, then moved to one with no room for it.
        set(.resting)
      }
    case .arranging, .starting, .needsPermission: break
    }
  }

  private func reveal(always: Bool, seconds: Double? = nil) {
    switch state {
    case .resting, .revealed: break
    case .arranging, .starting, .needsPermission: return
    }
    if state == .resting { openBefore = openMenus() }
    closePanel()
    set(.revealed(always: always))
    let delay = seconds ?? store.config.rehideAfter
    rehide = nil
    if delay > 0 { scheduleRehide(after: delay) }
    // Glyphs change, with badges for example, so a reveal is a chance to refresh them.
    Task {
      try? await Task.sleep(for: .milliseconds(300))
      if case .revealed = state { await glyphs.capture(items) }
    }
  }

  /// Hides after `delay`, but never while the pointer is in the menu bar or a menu is open.
  private func scheduleRehide(after delay: Double) {
    rehide?.cancel()
    rehide = Task {
      try? await Task.sleep(for: .seconds(delay))
      while !Task.isCancelled, Input.menuBarScreen() != nil || !openMenus().isSubset(of: openBefore)
      {
        try? await Task.sleep(for: .seconds(0.5))
      }
      if !Task.isCancelled { set(.resting) }
    }
  }

  /// Open menus, and popovers hanging off status items.
  private func openMenus() -> Set<CGWindowID> {
    Set(
      Window.all().filter {
        $0.onScreen
          && ($0.layer == Window.menuLayer
            || ($0.layer == Window.statusLayer && $0.frame.height > 60))
      }.map(\.id))
  }

  // MARK: Input

  private func received(_ event: Input.Event) {
    switch event {
    case .rearranged: adopt()
    case .hotkey: panel.isOpen ? closePanel() : openPanel(at: nil)
    case .elsewhere: if panel.isOpen { closePanel() }
    case .click, .scroll, .hover:
      guard state == .resting else {
        if event == .click, case .revealed = state { set(.resting) }
        return
      }
      if usesPanel(Input.menuBarScreen()) {
        if !panel.isOpen { openPanel(at: NSEvent.mouseLocation) }
      } else {
        // Where hidden items already show, the gesture reveals the rest.
        reveal(always: restsOpen)
      }
    }
  }

  /// Where there is room, the button expands the menu bar and leaves it open until the next
  /// click. Beside a notch it opens the strip. Option-click always opens the strip.
  private func buttonClicked() {
    let screen =
      status.clickPoint.flatMap { point in
        NSScreen.screens.first { $0.frame.insetBy(dx: 0, dy: -1).contains(point) }
      } ?? NSScreen.main
    if panel.isOpen {
      closePanel()
    } else if case .revealed = state {
      set(.resting)
    } else if usesPanel(screen) || NSEvent.modifierFlags.contains(.option) {
      openPanel(at: status.clickPoint)
    } else {
      reveal(always: false, seconds: 0)
    }
  }

  private func usesPanel(_ screen: NSScreen?) -> Bool {
    switch store.config.style {
    case .panel: true
    case .inline: false
    case .auto: screen?.auxiliaryTopRightArea != nil
    }
  }

  /// The user dragged items by hand, so the config follows them rather than undoing it.
  private func adopt() {
    guard state != .arranging else { return }
    Task {
      try? await Task.sleep(for: .milliseconds(400))
      await scan()
      // Items placed by a rule or for lack of room are not where the file says; leave those be.
      let now = config
      let spilled = overflow.union(
        items.map(\.id).filter { now.section(of: $0) != store.config.section(of: $0) })
      let next = store.config.adopting(
        slots.filter { slot in
          guard case .item(let id) = slot else { return true }
          return !spilled.contains(id)
        })
      if next != store.config {
        store.save(next)
        server.publish("config", snapshot())
      }
    }
  }

  // MARK: Panel

  private func openPanel(at point: NSPoint?, query: String = "") {
    let screen = point.flatMap { point in
      NSScreen.screens.first { $0.frame.insetBy(dx: 0, dy: -1).contains(point) }
    }
    guard let screen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
    let bar = screen.frame.maxY - max(24, screen.frame.maxY - screen.visibleFrame.maxY)
    fillPanel()
    panel.open(
      at: NSPoint(x: buttonX(on: screen) ?? point?.x ?? screen.frame.midX, y: bar), on: screen,
      query: query)
    server.publish("panel", snapshot())
    // Show what is known at once, then correct it if anything changed.
    Task {
      guard statusWindows() != windows, state == .resting else { return }
      await scan()
      if panel.isOpen { fillPanel() }
    }
  }

  /// Every display shows the button the same distance from its right edge.
  private func buttonX(on screen: NSScreen) -> Double? {
    refreshFrames()
    guard let button = items.first(where: { $0.id == Layout.ownItem }),
      let home = NSScreen.screens.first(where: {
        $0.frame.minX <= button.frame.midX && button.frame.midX < $0.frame.maxX
      })
    else { return nil }
    return screen.frame.maxX - (home.frame.maxX - button.frame.midX)
  }

  private func fillPanel() {
    let icons = Dictionary(items.map { ($0.id, $0) }) { first, _ in first }
    panel.model.rows = infos().compactMap { info in
      icons[info.id].map { item in
        let glyph = glyphs.image(for: item)
        return PanelModel.Row(
          info: info, icon: glyph ?? Icons.image(for: item), isGlyph: glyph != nil)
      }
    }
  }

  private func closePanel() {
    guard panel.isOpen else { return }
    panel.close()
    server.publish(state.name, snapshot())
  }

  /// Opens an item's menu, bringing the item on screen first so the menu lands under it.
  private func click(_ id: String, right: Bool) async -> Failure? {
    closePanel()
    if let arranging { _ = await arranging.value }
    guard let item = items.first(where: { $0.id == id }) else {
      return Failure("not_found", "\(id) is gone")
    }
    let index = slots.firstIndex(of: .item(id))
    let section = index.map { Layout.section(of: $0, in: slots) } ?? .visible
    if section != .visible {
      reveal(always: section == .alwaysHidden, seconds: 0.6)
      _ = await poll(for: .milliseconds(400)) {
        item.window.flatMap { Mover.frames([$0])?[$0] }.map { $0.minX > -500 } ?? true
      }
      // The app hears about its new position a beat after the window server does.
      try? await Task.sleep(for: .milliseconds(60))
    }
    let element = item.element
    let done = await blocking { element.perform(right ? kAXShowMenuAction : kAXPressAction) }
    return done ? nil : Failure("click_failed", "\(item.name) did not accept the click")
  }

  @discardableResult
  private func assign(_ id: String, _ section: SommelierCore.Section, drag: Bool) async -> [String]
  {
    store.save(store.config.assigning(id, to: section))
    forgetFailures()
    var moved = await arrange()
    func isPlaced() -> Bool { !infos().contains { $0.id == id && $0.section != $0.wanted } }
    // Beside a notch, one move can change which items are drawn, so a second try often lands.
    for _ in 0..<2 where drag && !isPlaced() {
      forgetFailures()
      moved += await arrange(drag: true)
    }
    if panel.isOpen { fillPanel() }
    return moved
  }

  private func contextMenu() -> NSMenu {
    let menu = NSMenu()
    func add(_ title: String, on: Bool = false, _ action: @escaping @MainActor () -> Void) {
      let entry = ClosureItem(title, action)
      entry.state = on ? .on : .off
      menu.addItem(entry)
    }
    if let failure = store.failure {
      menu.addItem(NSMenuItem(title: failure.message, action: nil, keyEquivalent: ""))
    }
    if state == .needsPermission {
      add("Grant Accessibility…") {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
          .map { _ = NSWorkspace.shared.open($0) }
      }
    }
    if case .revealed = state {
      add("Collapse") { [weak self] in self?.set(.resting) }
    } else {
      add("Expand") { [weak self] in self?.reveal(always: false, seconds: 0) }
      add("Expand Everything") { [weak self] in self?.reveal(always: true, seconds: 0) }
    }
    add("Search…") { [weak self] in self?.openPanel(at: self?.status.clickPoint) }
    add("Edit Config…") { _ = NSWorkspace.shared.open(Paths.config) }
    add("Open at Login", on: opensAtLogin) { [weak self] in
      guard let self else { return }
      _ = setLogin(!opensAtLogin)
    }
    menu.addItem(.separator())
    add("Quit Sommelier") { NSApp.terminate(nil) }
    return menu
  }

  // MARK: Commands

  private var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

  private func setLogin(_ on: Bool) -> Failure? {
    do {
      try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
      return nil
    } catch { return Failure("login_item", error.localizedDescription) }
  }

  private func infos() -> [ItemInfo] {
    let order = slots
    let spilled = overflow
    return items.filter { !$0.id.hasPrefix(Layout.ownItem) }.map { item in
      let index = order.firstIndex(of: .item(item.id))
      let section = index.map { Layout.section(of: $0, in: order) } ?? .visible
      return ItemInfo(
        id: item.id, name: item.name, pid: item.pid, section: section,
        wanted: !item.movable ? section : Layout.wanted(item.id, config: config, overflow: spilled),
        x: Int(item.frame.minX), width: Int(item.frame.width), spilled: spilled.contains(item.id),
        pinned: !item.movable, stuck: stuck[.item(item.id)] != nil)
    }
  }

  private func snapshot() -> Status {
    let infos = infos()
    return Status(
      state: panel.isOpen ? "panel" : state.name, accessibility: AXIsProcessTrusted(),
      openAtLogin: opensAtLogin, items: infos.count,
      misplaced: infos.filter { $0.section != $0.wanted }.count,
      notchRoom: notchRoom.map { Int($0) }, stuck: stuck.keys.map(label).sorted(),
      configPath: Paths.config.path,
      configError: store.failure?.message)
  }

  private func handle(_ request: Request) async -> Reply {
    var reply = Reply()
    let free: Set<Request.Command> = [.status, .config, .reload, .watch, .login, .quit]
    guard free.contains(request.cmd) || AXIsProcessTrusted() else {
      return .failed(
        .init(
          "no_permission", "allow Sommelier in System Settings > Privacy & Security > Accessibility"
        ))
    }
    switch request.cmd {
    case .status, .watch: reply.status = snapshot()
    case .config:
      reply.config = store.config
    case .list:
      if arranging == nil, statusWindows() != windows { await scan() }
      refreshFrames()
      reply.items = infos()
    case .search: openPanel(at: nil, query: request.item ?? "")
    case .show: reveal(always: request.on ?? false, seconds: request.seconds)
    case .hide:
      closePanel()
      if case .revealed = state { set(.resting) }
    case .toggle:
      if case .revealed = state {
        set(.resting)
      } else {
        reveal(always: request.on ?? false, seconds: request.seconds)
      }
    case .plan:
      await scan()
      reply.moves = plan(drag: true).map { "\(label($0.slot)) -> left of \(label($0.before))" }
    case .apply:
      forgetFailures()
      reply.moves = await arrange(drag: true)
      reply.status = snapshot()
    case .reload:
      if store.read() { configChanged() }
      if let failure = store.failure { return .failed(failure) }
      reply.config = store.config
    case .login:
      guard let on = request.on else {
        return .failed(.init("bad_request", "login needs on: true or false"))
      }
      if let failure = setLogin(on) { return .failed(failure) }
    case .quit: Task { NSApp.terminate(nil) }
    case .click, .set:
      guard let query = request.item else {
        return .failed(.init("bad_request", "\(request.cmd) needs an item"))
      }
      if arranging == nil, statusWindows() != windows { await scan() }
      switch Wire.find(query, in: infos()) {
      case .failure(let failure): return .failed(failure)
      case .success(let info) where request.cmd == .click:
        if let failure = await click(info.id, right: request.on ?? false) {
          return .failed(failure)
        }
        reply.items = [info]
      case .success(let info):
        guard let section = request.section else {
          return .failed(.init("bad_request", "set needs a section"))
        }
        guard !info.pinned else {
          return .failed(.init("pinned", "macOS does not let \(info.name) move"))
        }
        reply.moves = await assign(info.id, section, drag: false)
        reply.items = infos().filter { $0.id == info.id }
        if config.section(of: info.id) != section {
          return .failed(
            .init(
              "rule_wins", "saved, but a rule in the config places \(info.name) elsewhere right now"
            ))
        }
        if reply.items?.first.map({ $0.section != $0.wanted }) ?? true {
          return .failed(
            .init(
              "needs_mouse",
              "saved, but \(info.name) has to be dragged there. `som apply` does it, and borrows the mouse for a moment"
            ))
        }
      }
    }
    return reply
  }
}

private final class ClosureItem: NSMenuItem {
  private let run: @MainActor () -> Void
  init(_ title: String, _ run: @escaping @MainActor () -> Void) {
    self.run = run
    super.init(title: title, action: #selector(fire), keyEquivalent: "")
    target = self
  }
  @available(*, unavailable) required init(coder: NSCoder) { fatalError("not used") }
  // AppKit only sends menu actions on the main thread.
  @objc private func fire() {
    let run = run
    MainActor.assumeIsolated { run() }
  }
}
