//
//  CouponCampaign.swift
//  Segmentify

import Foundation

/// An engagement campaign linked to a coupon pool (scratch card, wheel of
/// fortune, countdown) that an event response asked the app to show
/// (SFY-28188). The app shows the campaign and, when the user plays it,
/// claims the coupon with `SegmentifyManager.claimCoupon(token:instanceId:completion:)`.
///
/// Delivered to `SegmentifyManager.couponCampaignHandler`. The same type exists
/// in the Android and React Native SDKs.
public struct CouponCampaign: Equatable {
    /// The campaign's id.
    public let instanceId: String
    /// The kind of campaign, for example `POP_UP_BANNER_COUNTDOWN`.
    public let type: String?
    /// Hand it to `claimCoupon` as it is. It is as good as the coupon: do not
    /// log or store it.
    public let claimToken: String

    /// Public so that host apps can build one in their own tests.
    public init(instanceId: String, type: String?, claimToken: String) {
        self.instanceId = instanceId
        self.type = type
        self.claimToken = claimToken
    }

    /// The coupon campaigns in the `campaigns` field of an event response: an
    /// array of arrays of campaign objects. A campaign without a claim token
    /// is not linked to a coupon pool and is left out.
    static func list(from campaigns: Any?) -> [CouponCampaign] {
        guard let groups = campaigns as? [Any] else {
            return []
        }
        var found: [CouponCampaign] = []
        for group in groups {
            // The backend sends groups; a campaign directly in the list is read too.
            let items = (group as? [Any]) ?? [group]
            for item in items {
                guard let campaign = item as? [String: Any],
                      let token = campaign["claimToken"] as? String,
                      !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }
                found.append(CouponCampaign(
                    instanceId: campaign["instanceId"] as? String ?? "",
                    type: campaign["type"] as? String,
                    claimToken: token
                ))
            }
        }
        return found
    }
}

/// Printing a campaign (`print`, `"\(campaign)"`, `dump`, the debugger) never
/// shows its claim token, as in the Android SDK.
extension CouponCampaign: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "CouponCampaign(instanceId=\(instanceId), type=\(type ?? "nil"), claimToken=<redacted>)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["instanceId": instanceId, "type": type as Any, "claimToken": "<redacted>"], displayStyle: .struct)
    }
}
