import Cocoa
import FlutterMacOS
import Sparkle

/// Updates the Mac app through Sparkle, from the list at SUFeedURL. Sparkle
/// never checks on its own (SUEnableAutomaticChecks is off): the app asks,
/// after the user agreed to it or pressed "Check for updates".
final class AppUpdater: NSObject {
  private let controller = SPUStandardUpdaterController(
    startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
  private let channel: FlutterMethodChannel
  private var started = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "voice_lab/updates", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "check" else {
        result(FlutterMethodNotImplemented)
        return
      }
      do {
        try self.check(quietly: call.arguments as? Bool ?? false)
        result(nil)
      } catch {
        result(FlutterError(code: "updater", message: error.localizedDescription, details: nil))
      }
    }
    addMenuItem()
  }

  /// A quiet check only shows something when there is an update.
  private func check(quietly: Bool) throws {
    let updater = controller.updater
    if !started {
      try updater.start()
      started = true
    }
    if quietly {
      updater.checkForUpdatesInBackground()
    } else {
      updater.checkForUpdates()
    }
  }

  /// "Check for Updates…" under "About Voice Lab", where Mac apps have it.
  private func addMenuItem() {
    guard let menu = NSApp.mainMenu?.items.first?.submenu else { return }
    let item = NSMenuItem(
      title: "Check for Updates…", action: #selector(checkFromMenu), keyEquivalent: "")
    item.target = self
    menu.insertItem(item, at: min(1, menu.numberOfItems))
  }

  @objc private func checkFromMenu() {
    do {
      try check(quietly: false)
    } catch {
      NSAlert(error: error).runModal()
    }
  }
}
