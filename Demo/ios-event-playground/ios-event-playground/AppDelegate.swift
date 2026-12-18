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
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Messaging.messaging().apnsToken = deviceToken
        let hex = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        print("APNs device token: \(hex)")
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("APNs registration failed: \(error.localizedDescription)")
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let userInfo = notification.request.content.userInfo
        let obj = NotificationModel()
        obj.type = NotificationType.VIEW
        obj.providerType = ProviderType.FIREBASE
        obj.instanceId = userInfo["instanceId"] as? String ?? ""
        SegmentifyManager.sharedManager().sendNotification(segmentifyObject: obj)
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo

        if let deepLinkString = userInfo["deeplink"] as? String,
           var components = URLComponents(string: deepLinkString) {
            var queryItems = components.queryItems ?? []
            if let image = userInfo["image"] as? String {
                queryItems.append(URLQueryItem(name: "image", value: image))
            }
            components.queryItems = queryItems
            if let finalUrl = components.url {
                DispatchQueue.main.async {
                    UIApplication.shared.open(finalUrl)
                }
            }
        }

        let obj = NotificationModel()
        obj.deviceToken = ""
        obj.type = NotificationType.CLICK
        obj.providerType = ProviderType.FIREBASE
        obj.instanceId = userInfo["instanceId"] as? String ?? ""
        SegmentifyManager.sharedManager().sendNotification(segmentifyObject: obj)
        completionHandler()
    }
}

extension AppDelegate: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        print("FCM Token: \(String(describing: fcmToken))")
        NotificationCenter.default.post(name: .fcmTokenUpdated, object: fcmToken)
    }
}
