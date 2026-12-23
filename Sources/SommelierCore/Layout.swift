/// One slot in the menu bar, left to right.
public enum Slot: Hashable, Sendable {
  case item(String)
  /// Everything left of this is always hidden.
  case alwaysDivider
  /// Everything between the dividers is hidden; everything right of this is visible.
  case hiddenDivider
}

/// Drag `slot` so that it sits immediately left of `before`.
public struct Move: Equatable, Sendable {
  public let slot: Slot
  public let before: Slot
  public init(slot: Slot, before: Slot) {
    self.slot = slot
    self.before = before
  }
}

public enum Layout {
  /// Sommelier's own button. It is always visible, never spills, and stays right-most.
  public static let ownItem = "sommelier"

  /// Visible items to hide so the rest fit in `budget` points: unlisted items first, then listed
  /// ones, each from the left. An item that already spilled comes back only once there is
  /// `slack` to spare, so an item whose width keeps changing cannot make others hop.
  public static func overflow(
    _ current: [Slot], widths: [String: Double], budget: Double, slack: Double = 40, config: Config
  ) -> Set<String> {
    let ids = current.compactMap { slot -> String? in
      guard case .item(let id) = slot, id != ownItem else { return nil }
      return config.section(of: id) == .visible ? id : nil
    }
    let listed = ids.filter { config.rank(of: $0, in: .visible) != nil }
    let total = (ids + [ownItem]).reduce(0) { $0 + widths[$1, default: 0] }
    func spill(_ budget: Double) -> Set<String> {
      (ids.filter { !listed.contains($0) } + listed)
        .reduce(into: (left: total, spilled: Set<String>())) { state, id in
          guard state.left > budget else { return }
          state.left -= widths[id, default: 0]
          state.spilled.insert(id)
        }.spilled
    }
    let out = current.enumerated().compactMap { index, slot -> String? in
      guard case .item(let id) = slot else { return nil }
      return section(of: index, in: current) == .visible ? nil : id
    }
    return spill(budget).union(spill(budget - slack).intersection(out))
  }

  public static func wanted(_ id: String, config: Config, overflow: Set<String>) -> Section {
    if id == ownItem { return .visible }
    let section = config.section(of: id)
    return section == .visible && overflow.contains(id) ? .hidden : section
  }

  public static func section(of index: Int, in slots: [Slot]) -> Section {
    if let always = slots.firstIndex(of: .alwaysDivider), index < always { return .alwaysHidden }
    if let hidden = slots.firstIndex(of: .hiddenDivider), index < hidden { return .hidden }
    return .visible
  }

  /// The order the config asks for. Items that are already in the right section keep their
  /// relative order; newcomers go next to the divider they crossed.
  public static func desired(_ current: [Slot], config: Config, overflow: Set<String> = [])
    -> [Slot]
  {
    func slots(_ target: Section) -> [Slot] {
      let here = current.enumerated().compactMap { index, slot -> (id: String, home: Bool)? in
        guard case .item(let id) = slot, wanted(id, config: config, overflow: overflow) == target
        else { return nil }
        return (id, section(of: index, in: current) == target)
      }
      let settled = here.filter(\.home).map(\.id)
      let arriving = here.filter { !$0.home }.map(\.id)
      let ids = target == .visible ? arriving + settled : settled + arriving
      let placed = config.enforceOrder ? ordered(ids, target, config) : ids
      return (placed.filter { $0 != ownItem } + placed.filter { $0 == ownItem }).map(Slot.item)
    }
    return slots(.alwaysHidden) + [.alwaysDivider] + slots(.hidden) + [.hiddenDivider]
      + slots(.visible)
  }

  /// Listed items take list order among themselves; unlisted items stay where they are.
  private static func ordered(_ ids: [String], _ section: Section, _ config: Config) -> [String] {
    let ranked = ids.enumerated().compactMap { index, id in
      config.rank(of: id, in: section).map { (rank: $0, index: index, id: id) }
    }
    let sorted = ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
    return zip(ranked, sorted).reduce(into: ids) { $0[$1.0.index] = $1.1.id }
  }

  /// The fewest drags that turn `current` into `desired`. Slots on a longest increasing
  /// subsequence stay put. Moves run right to left, so each `before` is already in place.
  /// `anchor` is what the last slot sits left of (the pinned system items).
  public static func plan(from current: [Slot], to desired: [Slot], anchor: Slot) -> [Move] {
    let positions = Dictionary(uniqueKeysWithValues: current.enumerated().map { ($1, $0) })
    let still = increasing(desired.compactMap { positions[$0] })
    return desired.indices.reversed().compactMap { index in
      let slot = desired[index]
      guard let position = positions[slot], !still.contains(position) else { return nil }
      return Move(slot: slot, before: index + 1 < desired.count ? desired[index + 1] : anchor)
    }
  }

  /// The moves that get closest to the config by placing the dividers alone, so the mouse is never
  /// needed. Every item stays where it is; dividers stay put unless moving them helps.
  public static func dividerMoves(
    _ current: [Slot], config: Config, overflow: Set<String> = [], anchor: Slot
  ) -> [Move] {
    guard let always = current.firstIndex(of: .alwaysDivider),
      let hidden = current.firstIndex(of: .hiddenDivider)
    else { return [] }
    let ids = current.compactMap { slot -> String? in
      if case .item(let id) = slot { id } else { nil }
    }
    let targets = ids.map { wanted($0, config: config, overflow: overflow) }
    // A cut is how many items sit left of a divider. Sommelier's own button must never be hidden.
    let limit = ids.firstIndex(of: ownItem) ?? ids.count
    func wrong(_ cut: (always: Int, hidden: Int)) -> Int {
      targets.enumerated().count { index, section in
        section
          != (index < cut.always ? .alwaysHidden : index < cut.hidden ? .hidden : .visible)
      }
    }
    let crossed = always > hidden
    let now = (always: always, hidden: hidden - 1)
    let cuts = (0...limit).flatMap { a in (a...limit).map { (always: a, hidden: $0) } }
    guard let best = cuts.min(by: { wrong($0) < wrong($1) }),
      crossed || now.hidden > limit || wrong(best) < wrong(now)
    else { return [] }
    func item(_ index: Int) -> Slot { index < ids.count ? .item(ids[index]) : anchor }
    // The right one first, because the left one may sit directly beside it.
    return [
      best.hidden == now.hidden && !crossed
        ? nil : Move(slot: .hiddenDivider, before: item(best.hidden)),
      best.always == now.always && !crossed
        ? nil
        : Move(
          slot: .alwaysDivider,
          before: best.always == best.hidden ? .hiddenDivider : item(best.always)),
    ].compactMap { $0 }
  }

  private static func increasing(_ values: [Int]) -> Set<Int> {
    var length = values.map { _ in 1 }
    var previous = values.map { _ in -1 }
    for end in values.indices {
      for start in 0..<end where values[start] < values[end] && length[start] >= length[end] {
        length[end] = length[start] + 1
        previous[end] = start
      }
    }
    guard let last = values.indices.max(by: { length[$0] < length[$1] }) else { return [] }
    let chain = sequence(first: last) { previous[$0] < 0 ? nil : previous[$0] }
    return Set(chain.map { values[$0] })
  }
}
