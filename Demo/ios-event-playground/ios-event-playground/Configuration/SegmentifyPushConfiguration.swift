import Foundation
import Segmentify

/// The account both demo apps (iOS and Android) run against: the Segmentify
/// Playground web shop, Vela Market. Its catalog is the demo's catalog.
/// These are production endpoints of an account that exists for playground use.
///
/// The Firebase project (`GoogleService-Info.plist`) is `segmentify-playground`,
/// the one this account's push settings name. The bundle id is still the one
/// of `Demo/native-push-app`. Firebase has no APNs key for it yet, so no
/// notification reaches the app.
enum SegmentifyPushConfiguration {
    static let apiKey = "6ad184bc-1561-432c-9422-fc862a8ee59a"
    static let dataCenterUrl = "https://per2.segmentify.com"
    static let pushDataCenterUrl = "https://psh2.segmentify.com"
    static let subDomain = "playground.segmentify.com"
    static let permissionInfoUserId = "2"

    static func apply() {
        SegmentifyManager.config(
            appkey: apiKey,
            dataCenterUrl: dataCenterUrl,
            subDomain: subDomain
        )
        SegmentifyManager.setPushConfig(dataCenterUrlPush: pushDataCenterUrl)
    }
}
