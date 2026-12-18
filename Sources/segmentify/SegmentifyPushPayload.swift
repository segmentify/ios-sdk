//
//  SegmentifyPushPayload.swift
//  Segmentify

import Foundation

public struct SegmentifyPushAction: Equatable {
    /// The action identifiers of the `segmentify_1` / `segmentify_2` categories, by position:
    /// `action0` is the first button of the push, `action1` the second (SFY-24754).
    public static let identifiers = ["action0", "action1"]

    public let action: String
    public let title: String
    public let icon: String?
    public let redirectUrl: String?
    public let deeplink: String?

    public init(action: String, title: String = "", icon: String? = nil, redirectUrl: String? = nil, deeplink: String? = nil) {
        self.action = action
        self.title = title
        self.icon = icon
        self.redirectUrl = redirectUrl
        self.deeplink = deeplink
    }
}

public struct SegmentifyPushPayload: Equatable {
    /// `aps.category` of a push with buttons starts with this (SFY-24754).
    public static let categoryPrefix = "segmentify_"
    /// The categories the app registers: one button, two buttons.
    public static let categories = ["segmentify_1", "segmentify_2"]

    public internal(set) var sgmVersion: String?
    public internal(set) var title: String
    public internal(set) var message: String
    public internal(set) var image: String?
    public internal(set) var redirectUrl: String?
    public internal(set) var deeplink: String?
    public internal(set) var tag: String?
    public internal(set) var instanceId: String?
    public internal(set) var apiKey: String?
    public internal(set) var dataCenterUrl: String?
    public internal(set) var userId: String?
    public internal(set) var actions: [SegmentifyPushAction]
    /// The tracked link of each button, in the order of `actions` (`""` where a button has none).
    public internal(set) var actionUrls: [String]
    /// `aps.category`: `segmentify_1` or `segmentify_2` for a push with buttons.
    public internal(set) var category: String?
    public internal(set) var providerType: ProviderType

    public var isV2: Bool {
        return sgmVersion != nil
    }

    public var targetUrl: String? {
        return deeplink ?? redirectUrl
    }

    /// Where the tapped button leads, for `response.actionIdentifier`: the button's deeplink,
    /// else its tracked link (`actionUrls`), else its redirect URL. `nil` for a tap that is
    /// not on a button of this push; open `targetUrl` then.
    ///
    /// The button is found by position: `action0` is `actions[0]`, as the categories number
    /// the buttons. The backend builds `actions` and `actionUrls` from the same buttons, so
    /// `actionUrls[n]` is the link of `actions[n]`.
    public func buttonTargetUrl(for actionIdentifier: String) -> String? {
        guard category?.hasPrefix(SegmentifyPushPayload.categoryPrefix) == true,
              let index = SegmentifyPushAction.identifiers.firstIndex(of: actionIdentifier),
              actions.indices.contains(index) else {
            return nil
        }
        let button = actions[index]
        let tracked = actionUrls.indices.contains(index) && !actionUrls[index].isEmpty ? actionUrls[index] : nil
        return button.deeplink ?? tracked ?? button.redirectUrl
    }

    public init(userInfo: [AnyHashable: Any]) {
        let alert = SegmentifyPushPayload.alert(from: userInfo["aps"])

        sgmVersion = SegmentifyPushPayload.string(userInfo["sgmVersion"])
        title = SegmentifyPushPayload.string(userInfo["title"]) ?? SegmentifyPushPayload.string(alert["title"]) ?? ""
        message = SegmentifyPushPayload.string(userInfo["message"]) ?? SegmentifyPushPayload.string(alert["body"]) ?? ""
        image = SegmentifyPushPayload.string(userInfo["image"])
        redirectUrl = SegmentifyPushPayload.string(userInfo["redirectUrl"])
        deeplink = SegmentifyPushPayload.string(userInfo["deeplink"])
        tag = SegmentifyPushPayload.string(userInfo["tag"])
        instanceId = SegmentifyPushPayload.string(userInfo["instanceId"])
        apiKey = SegmentifyPushPayload.string(userInfo["apiKey"])
        dataCenterUrl = SegmentifyPushPayload.string(userInfo["dataCenterUrl"])
        userId = SegmentifyPushPayload.string(userInfo["userId"])
        actions = SegmentifyPushPayload.actions(from: userInfo["actions"])
        actionUrls = SegmentifyPushPayload.list(from: userInfo["actionUrls"]).map { SegmentifyPushPayload.string($0) ?? "" }
        category = SegmentifyPushPayload.string((userInfo["aps"] as? [String: Any])?["category"])
        providerType = userInfo["gcm.message_id"] != nil ? .FIREBASE : .APNS
    }

    private static func string(_ value: Any?) -> String? {
        let text: String?
        switch value {
        case let value as String:
            text = value
        case let value as NSNumber where CFGetTypeID(value) != CFBooleanGetTypeID():
            text = value.stringValue
        default:
            text = nil
        }
        guard let text = text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    private static func alert(from aps: Any?) -> [String: Any] {
        guard let aps = aps as? [String: Any] else {
            return [:]
        }
        if let body = aps["alert"] as? String {
            return ["body": body]
        }
        return aps["alert"] as? [String: Any] ?? [:]
    }

    /// A JSON array, given as a string (FCM data) or an array (APNs); anything else is empty.
    private static func list(from value: Any?) -> [Any] {
        if let json = value as? String {
            guard let data = json.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data) else {
                return []
            }
            return parsed as? [Any] ?? []
        }
        return value as? [Any] ?? []
    }

    /// An item without an `action` name is kept and named by its position (`action0`,
    /// `action1`, …): the backend does not require the name, and dropping the item would put
    /// the next button on its tracked link (`actionUrls[n]`) and leave the category's last
    /// identifier without a button.
    private static func actions(from value: Any?) -> [SegmentifyPushAction] {
        return list(from: value).enumerated().compactMap { index, item in
            guard let item = item as? [String: Any] else {
                return nil
            }
            return SegmentifyPushAction(
                action: string(item["action"]) ?? "action\(index)",
                title: string(item["title"]) ?? "",
                icon: string(item["icon"]),
                redirectUrl: string(item["redirectUrl"]),
                deeplink: string(item["deeplink"])
            )
        }
    }
}
