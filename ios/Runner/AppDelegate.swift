import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let share = FlutterMethodChannel(
        name: "org.taqwa.app/share",
        binaryMessenger: controller.binaryMessenger
      )
      share.setMethodCallHandler { [weak controller] call, result in
        guard call.method == "shareText" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let text = call.arguments as? String, !text.isEmpty,
              let controller, controller.presentedViewController == nil else {
          result(FlutterError(code: "unavailable", message: nil, details: nil))
          return
        }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
          popover.sourceView = controller.view
          popover.sourceRect = CGRect(
            x: controller.view.bounds.midX, y: controller.view.bounds.maxY - 1, width: 1, height: 1
          )
          popover.permittedArrowDirections = []
        }
        controller.present(sheet, animated: true)
        result(nil)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
