import Flutter
import UIKit
import Measure

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Credentials come from ios/Flutter/Measure.xcconfig through Info.plist.
    let info = Bundle.main.infoDictionary ?? [:]
    let clientInfo = ClientInfo(
      apiKey: info["MeasureApiKey"] as? String ?? "",
      apiUrl: info["MeasureApiUrl"] as? String ?? ""
    )
    Measure.initialize(with: clientInfo, config: BaseMeasureConfig())

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
