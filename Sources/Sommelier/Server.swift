import Foundation
import SommelierCore

/// JSON lines over a Unix socket that only this user can open.
@MainActor
final class Server {
  var handle: (Request) async -> Reply = { _ in Reply() }
  private var listener: (any DispatchSourceRead)?
  private var watchers: [Int32: Connection] = [:]

  /// Returns false when another copy is already serving this socket.
  func start() -> Bool {
    let path = Paths.socket.path
    try? FileManager.default.createDirectory(
      at: Paths.socket.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let running = Socket.connect(path) {
      close(running)
      return false
    }
    unlink(path)
    guard let descriptor = Socket.listen(path) else { return false }
    let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
    source.setEventHandler { [weak self] in
      let client = accept(descriptor, nil, nil)
      guard client >= 0 else { return }
      MainActor.assumeIsolated { self?.serve(client) }
    }
    source.setCancelHandler { close(descriptor) }
    source.resume()
    listener = source
    return true
  }

  func stop() {
    listener?.cancel()
    unlink(Paths.socket.path)
  }

  func publish(_ event: String, _ status: Status) {
    var reply = Reply()
    reply.event = event
    reply.status = status
    let line = Wire.line(reply)
    watchers.values.forEach { $0.send(line) }
  }

  private func serve(_ client: Int32) {
    let connection = Connection(client)
    Task {
      for await line in connection.lines {
        switch Wire.request(line) {
        case .failure(let failure): connection.send(Wire.line(Reply.failed(failure)))
        case .success(let request):
          if request.cmd == .watch { watchers[client] = connection }
          connection.send(Wire.line(await handle(request)))
        }
      }
      watchers[client] = nil
      connection.finish()
    }
  }
}

/// Reads on its own queue and writes without blocking the main thread.
final class Connection: Sendable {
  let lines: AsyncStream<Data>
  private let descriptor: Int32
  private let output: DispatchQueue

  init(_ descriptor: Int32) {
    self.descriptor = descriptor
    output = DispatchQueue(label: "sommelier.connection.\(descriptor)")
    var on: Int32 = 1
    setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    var limit = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    lines = AsyncStream { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        var pending = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while pending.count < 1 << 20 {
          let count = Darwin.read(descriptor, &buffer, buffer.count)
          guard count > 0 else { break }
          pending.append(contentsOf: buffer[0..<count])
          while let end = pending.firstIndex(of: 10) {
            continuation.yield(Data(pending[pending.startIndex..<end]))
            pending = Data(pending[pending.index(after: end)...])
          }
        }
        continuation.finish()
      }
    }
  }

  func send(_ line: Data) {
    output.async { [descriptor] in _ = Socket.write(line, to: descriptor) }
  }

  func finish() {
    output.async { [descriptor] in close(descriptor) }
  }
}
