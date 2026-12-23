import Foundation

/// Where an item lives. The raw values are the names used in the config file and the CLI.
public enum Section: String, Codable, CaseIterable, Sendable {
  case visible, hidden, alwaysHidden
}

/// `~/.config/sommelier/config.json`. Every field is optional in the file; unknown fields are errors.
public struct Config: Codable, Equatable, Sendable {
  public enum Style: String, Codable, CaseIterable, Sendable {
    /// How items appear when you click or scroll the empty menu bar: `inline` slides them into
    /// it, `panel` opens the search panel, `auto` uses the panel on notched displays only.
    case auto, inline, panel
  }

  /// Overrides that apply while their condition holds. Later rules win.
  public var rules: [Rule] = []
  public var hidden: [String] = []
  public var alwaysHidden: [String] = []
  public var visible: [String] = []
  /// Section for items no list mentions.
  public var newItems: Section = .visible
  /// Arrange listed items in list order, left to right. Unlisted items stay where they are.
  public var enforceOrder = true
  /// When a notched display is attached, hide the leftmost visible items that would not fit
  /// beside the notch. Items listed in `visible` go last.
  public var fitNotch = true
  /// Keep the hidden section on show while a display with room for it is active.
  public var showAllOnLargeDisplays = false
  public var style: Style = .auto
  /// Seconds before revealed items hide again. 0 keeps them until toggled.
  public var rehideAfter: Double = 5
  public var clickToReveal = true
  public var scrollToReveal = true
  public var hoverToReveal = false
  /// Opens the search panel, for example "cmd+shift+b".
  public var hotkey: String?

  public init() {}

  enum CodingKeys: String, CodingKey, CaseIterable {
    case rules, hidden, alwaysHidden, visible, newItems, enforceOrder, style, rehideAfter
    case fitNotch, showAllOnLargeDisplays
    case clickToReveal, scrollToReveal, hoverToReveal, hotkey
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let base = Config()
    rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? base.rules
    hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? base.hidden
    alwaysHidden = try c.decodeIfPresent([String].self, forKey: .alwaysHidden) ?? base.alwaysHidden
    visible = try c.decodeIfPresent([String].self, forKey: .visible) ?? base.visible
    newItems = try c.decodeIfPresent(Section.self, forKey: .newItems) ?? base.newItems
    enforceOrder = try c.decodeIfPresent(Bool.self, forKey: .enforceOrder) ?? base.enforceOrder
    fitNotch = try c.decodeIfPresent(Bool.self, forKey: .fitNotch) ?? base.fitNotch
    showAllOnLargeDisplays =
      try c.decodeIfPresent(Bool.self, forKey: .showAllOnLargeDisplays)
      ?? base.showAllOnLargeDisplays
    style = try c.decodeIfPresent(Style.self, forKey: .style) ?? base.style
    rehideAfter = try c.decodeIfPresent(Double.self, forKey: .rehideAfter) ?? base.rehideAfter
    clickToReveal = try c.decodeIfPresent(Bool.self, forKey: .clickToReveal) ?? base.clickToReveal
    scrollToReveal =
      try c.decodeIfPresent(Bool.self, forKey: .scrollToReveal) ?? base.scrollToReveal
    hoverToReveal = try c.decodeIfPresent(Bool.self, forKey: .hoverToReveal) ?? base.hoverToReveal
    hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey)
  }

  public static func parse(_ data: Data) -> Result<Config, Failure> {
    let object: Any
    do { object = try JSONSerialization.jsonObject(with: data) } catch {
      return .failure(
        .init("bad_config", "config is not valid JSON: \(error.localizedDescription)"))
    }
    guard let fields = object as? [String: Any] else {
      return .failure(.init("bad_config", "config must be a JSON object"))
    }
    let known = Set(CodingKeys.allCases.map(\.rawValue))
    let unknown = (fields.keys.filter { !known.contains($0) } + Rule.unknownFields(fields["rules"]))
      .sorted()
    guard unknown.isEmpty else {
      return .failure(
        .init("bad_config", "unknown config fields: \(unknown.joined(separator: ", "))"))
    }
    do {
      let config = try JSONDecoder().decode(Config.self, from: data)
      if let failure = config.problem { return .failure(failure) }
      return .success(config)
    } catch let DecodingError.typeMismatch(_, context), let DecodingError.dataCorrupted(context) {
      let path = context.codingPath.map(\.stringValue).joined(separator: ".")
      return .failure(.init("bad_config", "\(path): \(context.debugDescription)"))
    } catch {
      return .failure(.init("bad_config", "\(error)"))
    }
  }

  private var problem: Failure? {
    if let hotkey, Hotkey(hotkey) == nil {
      return .init("bad_config", "hotkey: cannot parse \"\(hotkey)\"; use a form like cmd+shift+b")
    }
    if rules.contains(where: { $0.when == Rule.Condition() }) {
      return .init(
        "bad_config", "rules: every rule needs a condition in \"when\": host, external or textIn")
    }
    return rehideAfter < 0 ? .init("bad_config", "rehideAfter: must be 0 or more") : nil
  }

  public func encoded() -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    // Encoding a value made only of strings, numbers and booleans cannot fail.
    return ((try? encoder.encode(self)) ?? Data()) + Data("\n".utf8)
  }

  /// Exact IDs beat globs, so `com.foo.*` can be hidden while `com.foo.bar` stays visible.
  public func section(of id: String) -> Section {
    let lists: [(Section, [String])] = [
      (.visible, visible), (.hidden, hidden), (.alwaysHidden, alwaysHidden),
    ]
    let exact = lists.first { $0.1.contains(id) }
    return (exact ?? lists.first { $0.1.contains { Glob.matches($0, id) } })?.0 ?? newItems
  }

  /// The config with every rule that applies in `context` folded in.
  public func resolved(in context: Rule.Context) -> Config {
    rules.filter { $0.when.holds(in: context) }.reduce(self) { config, rule in
      var next = config
      let claimed = Set(rule.visible + rule.hidden + rule.alwaysHidden)
      next.visible = rule.visible + config.visible.filter { !claimed.contains($0) }
      next.hidden = config.hidden.filter { !claimed.contains($0) } + rule.hidden
      next.alwaysHidden = config.alwaysHidden.filter { !claimed.contains($0) } + rule.alwaysHidden
      next.newItems = rule.newItems ?? config.newItems
      return next
    }
  }

  /// Position of the entry that matches `id` in its section's list.
  func rank(of id: String, in section: Section) -> Int? {
    let list =
      switch section {
      case .visible: visible
      case .hidden: hidden
      case .alwaysHidden: alwaysHidden
      }
    return list.firstIndex(of: id) ?? list.firstIndex { Glob.matches($0, id) }
  }

  /// A copy with `id` assigned to `section`. Globs are left alone; the exact entry overrides them.
  public func assigning(_ id: String, to section: Section) -> Config {
    var next = self
    next.visible.removeAll { $0 == id }
    next.hidden.removeAll { $0 == id }
    next.alwaysHidden.removeAll { $0 == id }
    guard next.section(of: id) != section else { return next }
    switch section {
    case .visible: next.visible.insert(id, at: 0)
    case .hidden: next.hidden.append(id)
    case .alwaysHidden: next.alwaysHidden.append(id)
    }
    return next
  }

  /// A copy that matches what is on screen, after the user rearranged the menu bar by hand.
  /// Globs and entries for apps that are not running keep their place.
  public func adopting(_ slots: [Slot]) -> Config {
    let actual = slots.enumerated().compactMap { index, slot -> (id: String, section: Section)? in
      guard case .item(let id) = slot, id != Layout.ownItem else { return nil }
      return (id, Layout.section(of: index, in: slots))
    }
    let moved = actual.reduce(self) { config, item in
      config.section(of: item.id) == item.section
        ? config : config.assigning(item.id, to: item.section)
    }
    func sorted(_ list: [String]) -> [String] {
      let running = list.indices.filter { index in actual.contains { $0.id == list[index] } }
      let order = actual.map(\.id).filter(list.contains)
      return zip(running, order).reduce(into: list) { $0[$1.0] = $1.1 }
    }
    var next = moved
    next.visible = sorted(moved.visible)
    next.hidden = sorted(moved.hidden)
    next.alwaysHidden = sorted(moved.alwaysHidden)
    return next
  }
}

/// An error with a stable code that callers can match on.
public struct Failure: Error, Codable, Equatable, Sendable {
  public let code: String
  public let message: String
  public init(_ code: String, _ message: String) {
    self.code = code
    self.message = message
  }
}

enum Glob {
  static func matches(_ pattern: String, _ text: String) -> Bool {
    pattern.contains("*") && fnmatch(pattern, text, 0) == 0
  }
}

public struct Hotkey: Equatable, Sendable {
  public enum Modifier: String, Sendable { case cmd, shift, opt, ctrl }
  public let modifiers: Set<Modifier>
  public let keyCode: UInt32

  public init?(_ text: String) {
    let parts = text.lowercased().split(separator: "+").map(String.init)
    let names = parts.dropLast().compactMap(Modifier.init(rawValue:))
    guard let key = parts.last, let code = Self.codes[key],
      names.count == parts.count - 1, !names.isEmpty
    else { return nil }
    modifiers = Set(names)
    keyCode = code
  }

  private static let codes: [String: UInt32] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
    "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
    "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35,
    "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "tab": 48, "space": 49, "`": 50,
  ]
}
