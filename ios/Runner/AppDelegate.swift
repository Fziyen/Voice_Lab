import Flutter
import UIKit
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets practice reminders show while the app is open and report taps.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // "Remind me later" runs in a background engine; give it the plugins.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Recordings shared to Voice Lab from other apps.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VoiceLabIncomingFiles") {
      IncomingFiles.shared.attach(registrar)
    }
    // App icon choice from Settings: the default icon or one of the three
    // alternate icon sets in Assets.xcassets.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VoiceLabAppIcon") {
      let channel = FlutterMethodChannel(
        name: "voice_lab/app_icon", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        let names = [
          "flag_light": "AppIconFlagLight", "dark": "AppIconDark", "light": "AppIconLight",
        ]
        switch call.method {
        case "current":
          let current = UIApplication.shared.alternateIconName
          result(names.first(where: { $0.value == current })?.key ?? "default")
        case "set":
          guard let name = call.arguments as? String,
            name == "default" || names[name] != nil
          else {
            result(FlutterError(code: "unknown_icon", message: "Unknown icon", details: nil))
            return
          }
          guard UIApplication.shared.supportsAlternateIcons else {
            result(FlutterError(code: "unsupported", message: "Alternate icons unsupported", details: nil))
            return
          }
          UIApplication.shared.setAlternateIconName(names[name]) { error in
            if let error = error {
              result(FlutterError(code: "failed", message: error.localizedDescription, details: nil))
            } else {
              result(nil)
            }
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }
}

/// Recordings opened in Voice Lab from other apps (Share → Voice Lab, or
/// Open in from Files). Each file waits here until the Dart side collects it
/// with "take" on the voice_lab/incoming channel; "incoming" tells it more
/// arrived.
final class IncomingFiles: NSObject, FlutterSceneLifeCycleDelegate {
  static let shared = IncomingFiles()
  private var pending: [[String: String]] = []
  private var channel: FlutterMethodChannel?

  func attach(_ registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "voice_lab/incoming", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "take" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self.pending)
      self.pending.removeAll()
    }
    self.channel = channel
    registrar.addSceneDelegate(self)
  }

  // A file that launched the app.
  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let contexts = connectionOptions?.urlContexts else { return false }
    return add(contexts)
  }

  // A file sent to the running app.
  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    add(URLContexts)
  }

  private func add(_ contexts: Set<UIOpenURLContext>) -> Bool {
    let files = contexts.map(\.url).filter(\.isFileURL).compactMap(ownCopy)
    guard !files.isEmpty else { return false }
    pending.append(contentsOf: files.map { ["path": $0.path, "name": $0.lastPathComponent] })
    channel?.invokeMethod("incoming", arguments: nil)
    return true
  }

  /// iOS hands over a copy in Documents/Inbox. A file opened any other way
  /// is copied into the cache first, so the app owns what it later deletes.
  private func ownCopy(_ url: URL) -> URL? {
    let files = FileManager.default
    guard let documents = files.urls(for: .documentDirectory, in: .userDomainMask).first,
      let caches = files.urls(for: .cachesDirectory, in: .userDomainMask).first
    else { return nil }
    let inbox = documents.appendingPathComponent("Inbox").resolvingSymlinksInPath().path
    if url.resolvingSymlinksInPath().path.hasPrefix(inbox + "/") { return url }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let folder = caches.appendingPathComponent("incoming/\(UUID().uuidString)", isDirectory: true)
    do {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      let copy = folder.appendingPathComponent(url.lastPathComponent)
      try files.copyItem(at: url, to: copy)
      return copy
    } catch {
      try? files.removeItem(at: folder)
      return nil
    }
  }
}
