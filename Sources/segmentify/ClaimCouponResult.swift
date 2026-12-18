//
//  ClaimCouponResult.swift
//  Segmentify

import Foundation

/// The answer to `SegmentifyManager.claimCoupon(token:instanceId:completion:)`
/// (SFY-28188). The same type exists in the Android and React Native SDKs.
public struct ClaimCouponResult: Equatable {
    /// The user won a coupon: `code` and the other fields are filled in.
    public static let win = "WIN"
    /// The user played and did not win.
    public static let lose = "LOSE"
    /// No coupon can be given: the pool is empty, the token is not valid, or
    /// the claim could not be made (no connection, no session, an answer the
    /// SDK does not understand). Show `fallbackText`.
    public static let unavailable = "UNAVAILABLE"

    /// What to show when the result is UNAVAILABLE.
    public static let offerNotAvailableText = "Offer not available"

    /// `win`, `lose` or `unavailable`.
    public let result: String
    /// The slice of the wheel (or the field of the card) that won.
    public let sliceId: String?
    /// The coupon code. Do not log it.
    public let code: String?
    /// Where the coupon can be used, when the campaign has such a page.
    public let couponUrl: String?
    /// The coupon's text, as set in the panel.
    public let description: String?
    /// When the coupon expires, in milliseconds since 1970.
    public let expiresAt: Int64?

    /// `offerNotAvailableText` when the result is UNAVAILABLE, otherwise nil.
    public var fallbackText: String? {
        result == ClaimCouponResult.unavailable ? ClaimCouponResult.offerNotAvailableText : nil
    }

    /// Public so that host apps can build one in their own tests.
    public init(result: String, sliceId: String? = nil, code: String? = nil, couponUrl: String? = nil, description: String? = nil, expiresAt: Int64? = nil) {
        self.result = result
        self.sliceId = sliceId
        self.code = code
        self.couponUrl = couponUrl
        self.description = description
        self.expiresAt = expiresAt
    }

    static let unavailableResult = ClaimCouponResult(result: unavailable)

    /// The `reason` of an UNAVAILABLE answer whose token has expired: the token
    /// can be exchanged once for a new one.
    static let tokenExpiredReason = "TOKEN_EXPIRED"

    /// A claim answer and its `reason`, or nil when it is not an answer the
    /// SDK understands. The reason is not part of the public result.
    static func parse(_ answer: [String: Any]?) -> (result: ClaimCouponResult, reason: String?)? {
        guard let answer = answer, let result = answer["result"] as? String else {
            return nil
        }
        switch result {
        case win:
            return (ClaimCouponResult(
                result: win,
                sliceId: answer["sliceId"] as? String,
                code: answer["code"] as? String,
                couponUrl: answer["couponUrl"] as? String,
                description: answer["description"] as? String,
                expiresAt: (answer["expiresAt"] as? NSNumber)?.int64Value
            ), nil)
        case lose:
            return (ClaimCouponResult(result: lose), nil)
        case unavailable:
            return (unavailableResult, answer["reason"] as? String)
        default:
            return nil
        }
    }
}

/// Printing a result (`print`, `"\(result)"`, `String(describing:)`, `dump`,
/// the debugger) never shows the coupon code, as in the Android SDK. Not
/// `CustomStringConvertible`: `description` is the coupon's text.
extension ClaimCouponResult: CustomDebugStringConvertible, CustomReflectable {
    public var debugDescription: String {
        "ClaimCouponResult(result=\(result), sliceId=\(sliceId ?? "nil"), expiresAt=\(expiresAt.map { String($0) } ?? "nil"))"
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["result": result, "sliceId": sliceId as Any, "expiresAt": expiresAt as Any], displayStyle: .struct)
    }
}
