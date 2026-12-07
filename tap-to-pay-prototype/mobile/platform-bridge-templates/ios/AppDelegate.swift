import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let channelName = "ng.tapdesk/payment_acceptance"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)

    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(name: channelName, binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "isAvailable":
          result(false)
        case "startPayment":
          result(FlutterError(
            code: "SDK_NOT_CONFIGURED",
            message: "No financial institution payment SDK is configured.",
            details: nil
          ))
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return launched
  }
}
