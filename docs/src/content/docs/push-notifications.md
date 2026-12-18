---
title: "Push Notifications"
description: "Register the device with Segmentify and report views and clicks of push campaigns."
---

Segmentify sends push campaigns through Firebase Cloud Messaging (FCM) or APNs. Your app receives and displays the notifications; the SDK registers the device and reports what happens to each notification.

## Set up

Set the push data center next to `config`:

```swift
SegmentifyManager.config(appkey: "YOUR_API_KEY", dataCenterUrl: "https://gandalf-eu.segmentify.com", subDomain: "www.yourdomain.com")
SegmentifyManager.setPushConfig(dataCenterUrlPush: "https://gimli-eu.segmentify.com")   // your push data center URL
```

Without it the push methods print an error and send nothing.

Enable the **Push Notifications** capability for your target, request the user's permission with `UNUserNotificationCenter`, and call `registerForRemoteNotifications()`. If you deliver through Firebase, add Firebase Messaging as described in the [Firebase documentation](https://firebase.google.com/docs/cloud-messaging/ios/client). The SDK does not include Firebase.

## Register the device token

Send the token to Segmentify whenever you receive or refresh it.

```swift
// Firebase: MessagingDelegate
func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    guard let fcmToken else { return }
    let model = NotificationModel()
    model.type = NotificationType.PERMISSION_INFO
    model.providerType = ProviderType.FIREBASE     // use ProviderType.APNS with a raw APNs token
    model.deviceToken = fcmToken
    SegmentifyManager.sharedManager().sendNotification(segmentifyObject: model)
}
```

With APNs directly, send the hex string of the device token from `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` and set `providerType` to `.APNS`.

Without a registered token the user cannot be targeted by push campaigns.

## Report views and clicks

Build a `SegmentifyPushPayload` from the incoming message and hand it to the SDK.

```swift
extension AppDelegate: UNUserNotificationCenterDelegate {
    // shown while the app is in the foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let payload = SegmentifyPushPayload(userInfo: notification.request.content.userInfo)
        SegmentifyManager.sharedManager().handlePushReceived(payload)
        completionHandler([.banner, .sound, .badge])
    }

    // the user tapped the notification
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let payload = SegmentifyPushPayload(userInfo: response.notification.request.content.userInfo)
        SegmentifyManager.sharedManager().handlePushClicked(payload)
        if let target = payload.targetUrl, let url = URL(string: target) {
            DispatchQueue.main.async { UIApplication.shared.open(url) }
        }
        completionHandler()
    }
}
```

Set the delegate at launch: `UNUserNotificationCenter.current().delegate = self`.

`handlePushReceived` reports a view and `handlePushClicked` reports a click. Both need the payload's `instanceId`; a message without one is not a Segmentify campaign and is ignored.

## Action buttons

Push campaigns can carry up to two buttons. The SDK does not display them: your app registers the notification categories with the button titles and opens the links. The SDK tells Segmentify that the app can show buttons and reports which button was tapped.

### Turn it on

A push with buttons has `aps.category` `segmentify_1` (one button) or `segmentify_2` (two buttons), and the buttons have the identifiers `action0` and `action1`, by position. Use the SDK's constants (`SegmentifyPushPayload.categories`, `SegmentifyPushAction.identifiers`) instead of typing the strings: a typo fails silently, and the push arrives without buttons.

Register the categories, then call `enablePushActions()`, then send the token:

```swift
let titles = ["View", "Shop Now"]   // localize: the panel's button texts are not shown on iOS
let actions = zip(SegmentifyPushAction.identifiers, titles).map {
    UNNotificationAction(identifier: $0, title: $1, options: [.foreground])
}
UNUserNotificationCenter.current().setNotificationCategories([
    UNNotificationCategory(identifier: SegmentifyPushPayload.categories[0], actions: [actions[0]], intentIdentifiers: []),
    UNNotificationCategory(identifier: SegmentifyPushPayload.categories[1], actions: actions, intentIdentifiers: [])
    // your app's own categories, in the same call: it replaces every category
])
SegmentifyManager.enablePushActions()
// then send the token as in "Register the device token"
```

The `PERMISSION_INFO` registration then carries `supportsActions: true`, and Segmentify sends this device the button version of bulk push campaigns that have buttons.

:::caution
The flag is not stored. Segmentify updates `supportsActions` on **every** registration and stores a missing value as `false`, and the value lasts only while the app runs, so call `enablePushActions()` early at **every launch**, before the first registration, including a token refresh (`messaging(_:didReceiveRegistrationToken:)`) that can arrive before your own launch code. Once per launch is enough. To switch it off, for example in an update that removes the categories, call `SegmentifyManager.enablePushActions(false)`.
:::

### Report the tap and open the link

```swift
func userNotificationCenter(_ center: UNUserNotificationCenter,
                            didReceive response: UNNotificationResponse,
                            withCompletionHandler completionHandler: @escaping () -> Void) {
    let payload = SegmentifyPushPayload(userInfo: response.notification.request.content.userInfo)
    SegmentifyManager.sharedManager().handlePushClicked(payload, actionIdentifier: response.actionIdentifier)
    // A dismiss reaches here only for a category with .customDismissAction: open nothing.
    guard response.actionIdentifier != UNNotificationDismissActionIdentifier else {
        completionHandler()
        return
    }
    let target = payload.buttonTargetUrl(for: response.actionIdentifier) ?? payload.targetUrl
    if let target, let url = URL(string: target) {
        DispatchQueue.main.async { UIApplication.shared.open(url) }
    }
    completionHandler()
}
```

A tap on `action0` or `action1` of a `segmentify_` category is reported as a click with `params.actionId`. A dismiss sends nothing. Any other action, including a tap on the notification itself, is reported like `handlePushClicked(payload)`.

`buttonTargetUrl(for:)` finds the button by position (`action0` is the push's first button) and returns its deeplink, else its tracked link, else its redirect URL; it is `nil` for a tap that is not on a button of the push.

## The payload

| Property | Type | Description |
| --- | --- | --- |
| `title`, `message` | `String` | Text of the notification. Empty when not sent. |
| `image` | `String?` | Image URL. |
| `deeplink`, `redirectUrl` | `String?` | Where a tap should lead. |
| `targetUrl` | `String?` | `deeplink` if present, otherwise `redirectUrl`. |
| `instanceId` | `String?` | ID of the push campaign. Needed to report views and clicks. |
| `tag` | `String?` | Notification tag. |
| `actions` | `[SegmentifyPushAction]` | Action buttons, each with `action`, `title`, `icon`, `redirectUrl`, `deeplink`. |
| `actionUrls` | `[String]` | Tracked link of each button, in the order of `actions` (`""` where a button has none). |
| `category` | `String?` | `aps.category`: `segmentify_1` or `segmentify_2` for a push with buttons. |
| `providerType` | `ProviderType` | `.FIREBASE` or `.APNS`, detected from the message. |
| `isV2` | `Bool` | Whether the message uses the current payload format. |

## Attribute what happens next

After a click, the SDK remembers the campaign so you can attribute the visit that follows:

```swift
let utm = SegmentifyManager.sharedManager().getTrackingParameters()
// utm.utm_source, utm.utm_medium, utm.utm_campaign, utm.utm_content
```

Add these to the deep link or to your own analytics events if you track campaign sources.

## Checklist

- The push data center URL is set.
- The token is sent on first launch and on every refresh.
- Views are reported when a notification arrives, and clicks when it is tapped.
- The notification opens `targetUrl` when one is present.
- With buttons on: both categories are registered before `enablePushActions()`, which is called early at every launch, before the first registration.
