
import Flutter
import UIKit
import FirebaseCore
import FirebaseMessaging
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {

    let result = super.application(
      application,
      didFinishLaunchingWithOptions: launchOptions
    )

    UNUserNotificationCenter.current().delegate = self

    application.registerForRemoteNotifications()

    return result
  }

  // Foreground notification presentation - enables banner, badge, and sound
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.alert, .badge, .sound])
  }

  func didInitializeImplicitFlutterEngine(
    _ engineBridge: FlutterImplicitEngineBridge
  ) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let badgeRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "BMeeAppBadge")
    let badgeChannel = FlutterMethodChannel(
      name: "com.bme.beloli/app_badge",
      binaryMessenger: badgeRegistrar.messenger()
    )

    badgeChannel.setMethodCallHandler { call, result in
      guard call.method == "setBadge",
            let arguments = call.arguments as? [String: Any],
            let count = arguments["count"] as? Int,
            count >= 0 else {
        result(FlutterMethodNotImplemented)
        return
      }

      if #available(iOS 16.0, *) {
        UNUserNotificationCenter.current().setBadgeCount(count) { error in
          if let error = error {
            result(FlutterError(
              code: "BADGE_UPDATE_FAILED",
              message: error.localizedDescription,
              details: nil
            ))
          } else {
            result(nil)
          }
        }
      } else {
        UIApplication.shared.applicationIconBadgeNumber = count
        result(nil)
      }
    }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken

    super.application(
      application,
      didRegisterForRemoteNotificationsWithDeviceToken: deviceToken
    )
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    super.application(
      application,
      didFailToRegisterForRemoteNotificationsWithError: error
    )
  }
}
