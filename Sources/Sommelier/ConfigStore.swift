import Foundation
import SommelierCore

/// Owns the config file. Edits from outside arrive through `onChange` within a moment of saving; a
/// file that does not parse is reported and the last good config stays in force.
@MainActor
final class ConfigStore {
  private(set) var config = Config()
  private(set) var failure: Failure?
  var onChange: () -> Void = {}
  private var last = Data()
  private var watcher: (any DispatchSourceFileSystemObject)?
  private var fileWatcher: (any DispatchSourceFileSystemObject)?

  func start() {
    let folder = Paths.config.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if !FileManager.default.fileExists(atPath: Paths.config.path) { save(config) }
    read()
    // The folder sees editors that replace the file, and the file sees writes in place.
    watcher = watch(folder.path)
    fileWatcher = watch(Paths.config.path)
  }

  func save(_ next: Config) {
    let data = next.encoded()
    do {
      try data.write(to: Paths.config, options: .atomic)
      (config, last, failure) = (next, data, nil)
    } catch {
      failure = Failure("config_write", error.localizedDescription)
    }
  }

  @discardableResult
  func read() -> Bool {
    guard let data = try? Data(contentsOf: Paths.config), data != last else { return false }
    last = data
    switch Config.parse(data) {
    case .success(let next):
      failure = nil
      config = next
    case .failure(let problem): failure = problem
    }
    return true
  }

  private func watch(_ path: String) -> (any DispatchSourceFileSystemObject)? {
    let descriptor = open(path, O_EVTONLY)
    guard descriptor >= 0 else { return nil }
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend], queue: .main)
    source.setEventHandler { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        if path == Paths.config.path || self.fileWatcher?.isCancelled != false {
          self.fileWatcher?.cancel()
          self.fileWatcher = self.watch(Paths.config.path)
        }
        if self.read() { self.onChange() }
      }
    }
    source.setCancelHandler { close(descriptor) }
    source.resume()
    return source
  }
}
