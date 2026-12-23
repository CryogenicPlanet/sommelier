import Foundation

/// One JSON object per line in each direction over the Unix socket.
public struct Request: Codable, Equatable, Sendable {
  public enum Command: String, Codable, CaseIterable, Sendable {
    case status, list, search, show, hide, toggle, click, set, apply, plan, config, reload, watch,
      login, quit
  }
  public var cmd: Command
  /// An item ID, or any part of an ID or name that matches one item. `search`: text to start with.
  public var item: String?
  public var section: Section?
  /// `show`: include always-hidden items. `login`: turn on or off.
  public var on: Bool?
  /// `show`: seconds until items hide again, instead of `rehideAfter`.
  public var seconds: Double?

  public init(
    _ cmd: Command, item: String? = nil, section: Section? = nil, on: Bool? = nil,
    seconds: Double? = nil
  ) {
    self.cmd = cmd
    self.item = item
    self.section = section
    self.on = on
    self.seconds = seconds
  }
}

public struct ItemInfo: Codable, Equatable, Sendable {
  public let id: String
  public let name: String
  public let pid: Int32
  /// Where it is now, and where the config wants it.
  public let section: Section
  public let wanted: Section
  /// Left edge and width on the active display, in points. Hidden items have a negative `x`.
  public let x: Int
  public let width: Int
  /// Hidden only because it does not fit beside the notch.
  public let spilled: Bool
  /// macOS decides where it goes: the clock, Control Center and the microphone indicator.
  public let pinned: Bool
  /// Set when macOS or the app refused to let the item move.
  public let stuck: Bool
  public init(
    id: String, name: String, pid: Int32, section: Section, wanted: Section, x: Int, width: Int,
    spilled: Bool, pinned: Bool, stuck: Bool
  ) {
    self.id = id
    self.name = name
    self.pid = pid
    self.section = section
    self.wanted = wanted
    self.x = x
    self.width = width
    self.spilled = spilled
    self.pinned = pinned
    self.stuck = stuck
  }
}

public struct Status: Codable, Equatable, Sendable {
  public var state: String
  public var accessibility: Bool
  public var openAtLogin: Bool
  public var items: Int
  public var misplaced: Int
  /// Points for visible items beside the tightest notch, if any display has one.
  public var notchRoom: Int?
  public var stuck: [String]
  public var configPath: String
  public var configError: String?
  public init(
    state: String, accessibility: Bool, openAtLogin: Bool, items: Int, misplaced: Int,
    notchRoom: Int?, stuck: [String], configPath: String, configError: String?
  ) {
    self.state = state
    self.accessibility = accessibility
    self.openAtLogin = openAtLogin
    self.items = items
    self.misplaced = misplaced
    self.notchRoom = notchRoom
    self.stuck = stuck
    self.configPath = configPath
    self.configError = configError
  }
}

public struct Reply: Codable, Equatable, Sendable {
  public var ok: Bool
  public var error: Failure?
  public var items: [ItemInfo]?
  public var status: Status?
  public var config: Config?
  public var moves: [String]?
  /// `watch` sends one reply per event: hidden, revealed, panel, arranging, items, config.
  public var event: String?
  public init(ok: Bool = true) { self.ok = ok }

  public static func failed(_ failure: Failure) -> Reply {
    var reply = Reply(ok: false)
    reply.error = failure
    return reply
  }
}

public enum Wire {
  public static func line<T: Encodable>(_ value: T) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return ((try? encoder.encode(value)) ?? Data("{\"ok\":false}".utf8)) + Data("\n".utf8)
  }

  /// Unknown fields are rejected, so a typo never becomes a silently different command.
  public static func request(_ data: Data) -> Result<Request, Failure> {
    let known: Set<String> = ["cmd", "item", "section", "on", "seconds"]
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return .failure(.init("bad_request", "send one JSON object per line"))
    }
    let unknown = object.keys.filter { !known.contains($0) }.sorted()
    guard unknown.isEmpty else {
      return .failure(.init("bad_request", "unknown fields: \(unknown.joined(separator: ", "))"))
    }
    guard let request = try? JSONDecoder().decode(Request.self, from: data) else {
      let commands = Request.Command.allCases.map(\.rawValue).joined(separator: ", ")
      return .failure(.init("bad_request", "cmd must be one of: \(commands)"))
    }
    return .success(request)
  }

  /// Exact ID first, then a case-insensitive part of the ID or name that matches one item.
  public static func find(_ query: String, in items: [ItemInfo]) -> Result<ItemInfo, Failure> {
    if let exact = items.first(where: { $0.id == query }) { return .success(exact) }
    let hits = items.filter {
      $0.id.localizedCaseInsensitiveContains(query)
        || $0.name.localizedCaseInsensitiveContains(query)
    }
    guard let first = hits.first else {
      return .failure(.init("not_found", "no menu bar item matches \"\(query)\""))
    }
    guard hits.count == 1 else {
      let ids = hits.map(\.id).joined(separator: ", ")
      return .failure(.init("ambiguous", "\"\(query)\" matches \(ids)"))
    }
    return .success(first)
  }
}

public enum Paths {
  private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
  /// `SOMMELIER_DIR` moves both files, so a development copy can run on its own config.
  private static var override: URL? {
    ProcessInfo.processInfo.environment["SOMMELIER_DIR"].map { URL(filePath: $0) }
  }
  public static var config: URL {
    (override ?? home.appending(path: ".config/sommelier")).appending(path: "config.json")
  }
  public static var glyphs: URL {
    (override ?? home.appending(path: "Library/Caches/Sommelier")).appending(path: "glyphs")
  }
  public static var socket: URL {
    (override ?? home.appending(path: "Library/Application Support/Sommelier"))
      .appending(path: "som.sock")
  }
}
