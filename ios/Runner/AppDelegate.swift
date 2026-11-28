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
    // App icon choice from Settings: the default icon or one of the two
    // alternate icon sets in Assets.xcassets.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "VoiceLabAppIcon") {
      let channel = FlutterMethodChannel(
        name: "voice_lab/app_icon", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        let names = ["dark": "AppIconDark", "light": "AppIconLight"]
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
