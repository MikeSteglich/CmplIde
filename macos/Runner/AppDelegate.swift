import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // files opened in the Finder; they are kept until the app asks for them
  private var waiting: [String] = []
  private var channel: FlutterMethodChannel?
  private var ready = false

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "cmplStudio/files", binaryMessenger: messenger)
    channel!.setMethodCallHandler { [weak self] call, result in
      if call.method == "trash", let path = call.arguments as? String {
        return result((try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)) != nil)
      }
      guard let self = self, call.method == "ready" else { return result(FlutterMethodNotImplemented) }
      self.ready = true
      result(self.waiting)
      self.waiting = []
    }
  }

  override func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls where url.isFileURL {
      if ready {
        channel?.invokeMethod("open", arguments: url.path)
      } else {
        waiting.append(url.path)
      }
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
