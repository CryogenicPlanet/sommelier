/// A conditional change to the lists, for example "show the calendar while it has an event".
public struct Rule: Codable, Equatable, Sendable {
  /// Every field given must hold.
  public struct Condition: Codable, Equatable, Sendable {
    /// This Mac's local host name. `*` matches anything.
    public var host: String?
    /// Whether a display other than the built-in one is attached.
    public var external: Bool?
    /// An item ID that is showing text next to its icon, such as an upcoming event.
    public var textIn: String?

    public init(host: String? = nil, external: Bool? = nil, textIn: String? = nil) {
      self.host = host
      self.external = external
      self.textIn = textIn
    }

    func holds(in context: Context) -> Bool {
      if let host, host != context.host, !Glob.matches(host, context.host) { return false }
      if let external, external != context.external { return false }
      return textIn.map(context.itemsWithText.contains) ?? true
    }
  }

  /// The facts conditions are checked against.
  public struct Context: Equatable, Sendable {
    public var host: String
    public var external: Bool
    public var itemsWithText: Set<String>
    public init(host: String, external: Bool, itemsWithText: Set<String>) {
      self.host = host
      self.external = external
      self.itemsWithText = itemsWithText
    }
  }

  public var when: Condition
  public var visible: [String]
  public var hidden: [String]
  public var alwaysHidden: [String]
  public var newItems: Section?

  public init(
    when: Condition, visible: [String] = [], hidden: [String] = [], alwaysHidden: [String] = [],
    newItems: Section? = nil
  ) {
    self.when = when
    self.visible = visible
    self.hidden = hidden
    self.alwaysHidden = alwaysHidden
    self.newItems = newItems
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    when = try c.decode(Condition.self, forKey: .when)
    visible = try c.decodeIfPresent([String].self, forKey: .visible) ?? []
    hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
    alwaysHidden = try c.decodeIfPresent([String].self, forKey: .alwaysHidden) ?? []
    newItems = try c.decodeIfPresent(Section.self, forKey: .newItems)
  }

  static func unknownFields(_ rules: Any?) -> [String] {
    (rules as? [[String: Any]] ?? []).flatMap { rule in
      let fields = rule.keys.filter {
        !["when", "visible", "hidden", "alwaysHidden", "newItems"].contains($0)
      }
      let conditions = (rule["when"] as? [String: Any] ?? [:]).keys
        .filter { !["host", "external", "textIn"].contains($0) }
      return fields.map { "rules.\($0)" } + conditions.map { "rules.when.\($0)" }
    }
  }
}
