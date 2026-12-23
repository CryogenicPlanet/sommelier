import Foundation
import SommelierCore

let usage = """
  som: control Sommelier, the menu bar manager

    som list                       every item, where it is and where it belongs
    som search [text]              open the search panel
    som click <item> [--right]     open an item's menu, hidden or not
    som set <item> <section>       move to visible, hidden or alwaysHidden, and save it
    som show [--all] [--for SECS]  reveal hidden items; --for 0 keeps them
    som hide | toggle              hide again, or switch
    som plan | apply               preview or make the moves the config asks for
    som config | reload            print the config, or read the file again
    som status                     state, permission, config errors
    som watch                      print events as JSON lines until stopped
    som login on|off               open at login
    som quit

  <item> is an ID from `som list`, or any part of an ID or name that matches one item.
  Add --json for the raw reply. Exit codes: 0 ok, 1 failed, 2 usage, 3 not running.
  Config: \(Paths.config.path)
  """

func fail(_ text: String, _ code: Int32) -> Never {
  FileHandle.standardError.write(Data((text + "\n").utf8))
  exit(code)
}

/// Pulls flags out of the arguments, leaving the words.
func parse(_ arguments: [String]) -> Request {
  var words = arguments
  func flag(_ name: String) -> Bool {
    let found = words.contains(name)
    words.removeAll { $0 == name }
    return found
  }
  let all = flag("--all")
  let right = flag("--right")
  var seconds: Double?
  if let index = words.firstIndex(of: "--for") {
    guard index + 1 < words.count, let value = Double(words[index + 1]), value >= 0 else {
      fail("--for needs a number of seconds", 2)
    }
    seconds = value
    words.removeSubrange(index...index + 1)
  }
  if let unknown = words.first(where: { $0.hasPrefix("--") }) {
    fail("unknown option \(unknown)", 2)
  }
  guard let name = words.first, let cmd = Request.Command(rawValue: name) else { fail(usage, 2) }
  let rest = Array(words.dropFirst())
  func expect(_ count: ClosedRange<Int>, _ form: String) {
    if !count.contains(rest.count) { fail("usage: som \(form)", 2) }
  }
  switch cmd {
  case .search: return Request(cmd, item: rest.isEmpty ? nil : rest.joined(separator: " "))
  case .click:
    expect(1...1, "click <item> [--right]")
    return Request(cmd, item: rest[0], on: right)
  case .set:
    expect(2...2, "set <item> visible|hidden|alwaysHidden")
    guard let section = Section(rawValue: rest[1]) else {
      fail("section must be visible, hidden or alwaysHidden", 2)
    }
    return Request(cmd, item: rest[0], section: section)
  case .show, .toggle:
    expect(0...0, "\(name) [--all] [--for SECS]")
    return Request(cmd, on: all, seconds: seconds)
  case .login:
    expect(1...1, "login on|off")
    guard ["on", "off"].contains(rest[0]) else { fail("usage: som login on|off", 2) }
    return Request(cmd, on: rest[0] == "on")
  case .status, .list, .hide, .apply, .plan, .config, .reload, .watch, .quit:
    expect(0...0, name)
    return Request(cmd)
  }
}

func pad(_ text: String, _ width: Int) -> String {
  text + String(repeating: " ", count: max(1, width - text.count))
}

func describe(_ item: ItemInfo) -> String {
  let notes = [
    item.pinned ? "pinned" : nil, item.spilled ? "no room beside notch" : nil,
    item.stuck ? "stuck" : nil, item.section != item.wanted ? "wants \(item.wanted.rawValue)" : nil,
  ].compactMap { $0 }
  return pad(item.section.rawValue, 13) + pad(item.name, 26) + item.id
    + (notes.isEmpty ? "" : "  (\(notes.joined(separator: ", ")))")
}

func render(_ reply: Reply) {
  reply.items.map { $0.forEach { print(describe($0)) } }
  if let moves = reply.moves {
    print(moves.isEmpty ? "nothing to move" : moves.joined(separator: "\n"))
  }
  if let status = reply.status {
    print("state: \(status.state), \(status.items) items, \(status.misplaced) misplaced")
    status.notchRoom.map { print("room beside notch: \($0) points") }
    if !status.accessibility { print("Accessibility is not granted") }
    if !status.stuck.isEmpty { print("stuck: \(status.stuck.joined(separator: ", "))") }
    print("open at login: \(status.openAtLogin ? "on" : "off")")
    print("config: \(status.configPath)\(status.configError.map { "\nconfig error: \($0)" } ?? "")")
  }
  if let config = reply.config {
    print(String(decoding: config.encoded(), as: UTF8.self), terminator: "")
  }
}

var arguments = Array(CommandLine.arguments.dropFirst())
let json = arguments.contains("--json")
arguments.removeAll { $0 == "--json" }
if arguments.isEmpty || ["help", "--help", "-h"].contains(arguments[0]) {
  print(usage)
  exit(0)
}
let request = parse(arguments)
guard let socket = Socket.connect(Paths.socket.path) else {
  fail("Sommelier is not running", 3)
}
_ = Socket.write(Wire.line(request), to: socket)
let input = FileHandle(fileDescriptor: socket)
var pending = Data()
while true {
  let chunk = input.availableData
  if chunk.isEmpty { fail("Sommelier closed the connection", 3) }
  pending.append(chunk)
  while let end = pending.firstIndex(of: 10) {
    let line = Data(pending[pending.startIndex..<end])
    pending = Data(pending[pending.index(after: end)...])
    if request.cmd == .watch {
      FileHandle.standardOutput.write(line + Data("\n".utf8))
      continue
    }
    guard let reply = try? JSONDecoder().decode(Reply.self, from: line) else {
      fail("could not read the reply; rebuild som and Sommelier together", 1)
    }
    if json { print(String(decoding: line, as: UTF8.self)) } else if reply.ok { render(reply) }
    if let error = reply.error, !json { fail("\(error.code): \(error.message)", 1) }
    exit(reply.ok ? 0 : 1)
  }
}
