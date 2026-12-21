import FirebaseCore
import FirebaseMessaging
import Segmentify
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Before the SDK is configured, so its first key request is in the drawer too.
        Sdk.observeRequests()
        SegmentifyConfiguration.apply()
        // Before the first event, so no coupon campaign of its response is missed.
        Sdk.observeCouponCampaigns()
        FirebaseApp.configure()

        UNUserNotificationCenter.current().delegate = self
        Messaging.messaging().delegate = self

        // The Home tab sends the first page view (Demo/HomeView.swift).
        application.registerForRemoteNotifications()
        // A permission given in an earlier run; asking is the push screen's button.
        PushSystem.readPermission()
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("APNs registration failed: \(error.localizedDescription)")
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// A notification arrived while the app is open: report its view and show it.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        DispatchQueue.main.async {
            Sdk.push.received(SdkPushEvents.shared.notice(for: userInfo))
        }
        completionHandler([.banner, .sound, .badge])
    }

    /// A notification was tapped: report the click and open what its link names.
    /// A dismissal is not a tap.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let action = response.actionIdentifier
        if action != UNNotificationDismissActionIdentifier {
            DispatchQueue.main.async {
                let notice = SdkPushEvents.shared.notice(for: userInfo)
                Sdk.push.tapped(notice, actionId: action == UNNotificationDefaultActionIdentifier ? nil : action)
            }
        }
        completionHandler()
    }
}

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        // The event playground listens for this.
        NotificationCenter.default.post(name: .fcmTokenUpdated, object: fcmToken)
        if let fcmToken = fcmToken {
            DispatchQueue.main.async { Sdk.push.tokenIs(fcmToken) }
        }
    }
}
