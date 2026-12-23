import AppKit

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
  private let controller = Controller()

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard controller.start() else {
      FileHandle.standardError.write(Data("Sommelier is already running\n".utf8))
      exit(1)
    }
  }

  func applicationWillTerminate(_ notification: Notification) { controller.stop() }
}

let app = NSApplication.shared
let delegate = Delegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
