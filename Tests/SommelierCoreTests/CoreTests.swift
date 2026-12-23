import Foundation
import Testing

@testable import SommelierCore

private func item(_ id: String) -> Slot { .item(id) }

/// Applies moves the way the menu bar does: take the slot out, put it back left of `before`.
private func run(_ moves: [Move], on slots: [Slot]) -> [Slot] {
  moves.reduce(slots + [item("clock")]) { order, move in
    var next = order.filter { $0 != move.slot }
    next.insert(move.slot, at: next.firstIndex(of: move.before) ?? next.endIndex)
    return next
  }.dropLast()
}

@Test func plansReachTheDesiredOrderForRandomBars() {
  var random = SystemRandomNumberGenerator()
  for _ in 0..<300 {
    let ids = (0..<Int.random(in: 1...30, using: &random)).map { "app\($0)" }
    var config = Config()
    config.enforceOrder = Bool.random(using: &random)
    for id in ids.shuffled(using: &random) {
      config = config.assigning(id, to: Section.allCases.randomElement(using: &random) ?? .visible)
    }
    let current = (ids.map(item) + [.alwaysDivider, .hiddenDivider]).shuffled(using: &random)
    let desired = Layout.desired(current, config: config)
    let result = run(Layout.plan(from: current, to: desired, anchor: item("clock")), on: current)
    #expect(result == desired)
    for (index, slot) in result.enumerated() {
      guard case .item(let id) = slot else { continue }
      #expect(Layout.section(of: index, in: result) == config.section(of: id))
    }
    #expect(
      Layout.plan(from: result, to: Layout.desired(result, config: config), anchor: item("clock"))
        .isEmpty)
  }
}

@Test func hidingOneItemIsOneMove() {
  let current: [Slot] = [
    .alwaysDivider, item("a"), .hiddenDivider, item("b"), item("c"), item("d"),
  ]
  let config = Config().assigning("a", to: .hidden).assigning("c", to: .hidden)
  let moves = Layout.plan(
    from: current, to: Layout.desired(current, config: config), anchor: item("clock"))
  #expect(moves == [Move(slot: item("c"), before: .hiddenDivider)])
}

@Test func exactIdsBeatGlobs() {
  var config = Config()
  config.hidden = ["com.foo.*"]
  config.visible = ["com.foo.bar"]
  #expect(config.section(of: "com.foo.bar") == .visible)
  #expect(config.section(of: "com.foo.baz") == .hidden)
  #expect(config.section(of: "org.other") == .visible)
}

@Test func assigningNeverLeavesAnItemInTwoLists() {
  let config = Config().assigning("a", to: .hidden).assigning("a", to: .alwaysHidden)
  #expect(config.hidden.isEmpty)
  #expect(config.alwaysHidden == ["a"])
  #expect(config.assigning("a", to: .visible).alwaysHidden.isEmpty)
}

@Test func configRoundTripsAndRejectsMistakes() {
  let config = Config().assigning("a", to: .hidden)
  #expect(Config.parse(config.encoded()) == .success(config))
  #expect(Config.parse(Data("{}".utf8)) == .success(Config()))
  for bad in [
    #"{"hiden":[]}"#, #"{"style":"sideways"}"#, #"{"hotkey":"b"}"#, #"{"rehideAfter":-1}"#,
    #"{"rules":[{"when":{}}]}"#, #"{"rules":[{"when":{"hots":"a"}}]}"#,
    #"{"rules":[{"visible":["a"]}]}"#, "[]", "{",
  ] {
    guard case .failure(let failure) = Config.parse(Data(bad.utf8)) else {
      Issue.record("accepted \(bad)")
      continue
    }
    #expect(failure.code == "bad_config")
  }
}

@Test func requestsAreStrict() {
  #expect(
    Wire.request(Data(#"{"cmd":"show","seconds":3}"#.utf8)) == .success(Request(.show, seconds: 3)))
  for bad in [#"{"cmd":"explode"}"#, #"{"cmd":"show","secs":3}"#, "nope"] {
    guard case .failure = Wire.request(Data(bad.utf8)) else {
      Issue.record("accepted \(bad)")
      continue
    }
  }
}

@Test func queriesMustMatchOneItem() {
  let items = ["com.a.one", "com.a.two"].map {
    ItemInfo(
      id: $0, name: $0, pid: 1, section: .visible, wanted: .visible, x: 0, width: 30,
      spilled: false, pinned: false,
      stuck: false)
  }
  #expect(Wire.find("TWO", in: items) == .success(items[1]))
  guard case .failure(let many) = Wire.find("com.a", in: items) else {
    Issue.record("matched")
    return
  }
  #expect(many.code == "ambiguous")
}

@Test func spillsUnlistedItemsFromTheLeftFirst() {
  let current: [Slot] = [
    .alwaysDivider, .hiddenDivider, item("a"), item("b"), item("c"), item("sommelier"),
  ]
  var config = Config()
  config.visible = ["a"]
  let widths = ["a": 40.0, "b": 40, "c": 40, "sommelier": 30]
  func spill(_ budget: Double) -> Set<String> {
    Layout.overflow(current, widths: widths, budget: budget, config: config)
  }
  #expect(spill(150).isEmpty)
  #expect(spill(149) == ["b"])
  #expect(spill(80) == ["b", "c"])
  #expect(spill(0) == ["a", "b", "c"])
  // Spilled items land left of the divider, and planning again changes nothing.
  let next = Layout.desired(current, config: config, overflow: spill(149))
  #expect(
    next == [.alwaysDivider, item("b"), .hiddenDivider, item("a"), item("c"), item("sommelier")])
  #expect(Layout.overflow(next, widths: widths, budget: 149, config: config) == ["b"])
}

@Test func adoptsAManualArrangement() {
  var config = Config()
  config.hidden = ["b", "gone", "a"]
  let bar: [Slot] = [
    .alwaysDivider, item("a"), item("b"), item("c"), .hiddenDivider, item("sommelier"),
  ]
  let next = config.adopting(bar)
  #expect(next.hidden == ["a", "gone", "b", "c"])
  #expect(Layout.desired(bar, config: next) == bar)
}

@Test func rulesApplyOnlyWhileTheirConditionHolds() {
  var config = Config()
  config.newItems = .hidden
  config.visible = ["wifi"]
  config.rules = [
    Rule(when: .init(textIn: "calendar"), visible: ["calendar"]),
    Rule(when: .init(host: "studio*", external: true), hidden: ["wifi"], newItems: .visible),
  ]
  #expect(Config.parse(config.encoded()) == .success(config))
  func sections(_ host: String, _ external: Bool, _ text: Set<String>) -> [Section] {
    let now = config.resolved(in: .init(host: host, external: external, itemsWithText: text))
    return ["wifi", "calendar", "other"].map(now.section)
  }
  #expect(sections("laptop", true, []) == [.visible, .hidden, .hidden])
  #expect(sections("laptop", false, ["calendar"]) == [.visible, .visible, .hidden])
  #expect(sections("studio-2", true, []) == [.hidden, .visible, .visible])
  #expect(sections("studio-2", false, []) == [.visible, .hidden, .hidden])
}

@Test func theButtonStaysRightMost() {
  var config = Config()
  config.visible = ["a", "wifi"]
  let current: [Slot] = [
    .alwaysDivider, .hiddenDivider, item("a"), item("sommelier"), item("wifi"), item("new"),
  ]
  let desired = Layout.desired(current, config: config)
  #expect(desired.last == item("sommelier"))
  #expect(
    Layout.plan(from: current, to: desired, anchor: item("clock"))
      == [Move(slot: item("sommelier"), before: item("clock"))])
}

@Test func tidyingUpOnlyEverMovesTheDividers() {
  var random = SystemRandomNumberGenerator()
  for _ in 0..<300 {
    let ids = (0..<Int.random(in: 1...30, using: &random)).map { "app\($0)" } + [Layout.ownItem]
    let config = ids.dropLast().reduce(Config()) {
      $0.assigning($1, to: Section.allCases.randomElement(using: &random) ?? .visible)
    }
    let current = (ids.map(item) + [.alwaysDivider, .hiddenDivider]).shuffled(using: &random)
    let moves = Layout.dividerMoves(current, config: config, anchor: item("clock"))
    #expect(moves.allSatisfy { $0.slot == .alwaysDivider || $0.slot == .hiddenDivider })
    let result = run(moves, on: current)
    func misplaced(_ slots: [Slot]) -> Int {
      slots.enumerated().count { index, slot in
        guard case .item(let id) = slot else { return false }
        return Layout.section(of: index, in: slots)
          != Layout.wanted(id, config: config, overflow: [])
      }
    }
    #expect(
      result.filter { if case .item = $0 { true } else { false } }
        == current.filter { if case .item = $0 { true } else { false } })
    #expect(result.firstIndex(of: .hiddenDivider)! < result.firstIndex(of: item(Layout.ownItem))!)
    #expect(result.firstIndex(of: .alwaysDivider)! < result.firstIndex(of: .hiddenDivider)!)
    let shown =
      current.firstIndex(of: .hiddenDivider)! < current.firstIndex(of: item(Layout.ownItem))!
    let straight = current.firstIndex(of: .alwaysDivider)! < current.firstIndex(of: .hiddenDivider)!
    if shown && straight { #expect(misplaced(result) <= misplaced(current)) }
    #expect(Layout.dividerMoves(result, config: config, anchor: item("clock")).isEmpty)
  }
}

@Test func aNewIconAmongHiddenOnesNeedsNoDrag() {
  var config = Config()
  config.newItems = .hidden
  config.visible = ["wifi"]
  config.alwaysHidden = ["game"]
  let current: [Slot] = [
    item("game"), item("new"), .alwaysDivider, item("old"), .hiddenDivider, item("wifi"),
    item("sommelier"),
  ]
  #expect(
    Layout.dividerMoves(current, config: config, anchor: item("clock"))
      == [Move(slot: .alwaysDivider, before: item("new"))])
}
