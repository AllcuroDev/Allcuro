import Flutter
import GoogleMaps
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Google Maps key from Info.plist `GMSApiKey`, which is filled from the
    // MAPS_API_KEY build setting in ios/Flutter/Secrets.xcconfig (git-ignored).
    // The SDK must always be given a key before a map is shown, so an unset
    // key falls back to a placeholder (the map then shows no tiles).
    let key = (Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String) ?? ""
    GMSServices.provideAPIKey(key.isEmpty || key.hasPrefix("$(") ? "MAPS_API_KEY_NOT_SET" : key)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
