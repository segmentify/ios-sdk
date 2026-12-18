//
//  SegmentifyManager+CouponClaim.swift
//  Segmentify

import Foundation
import UIKit

/// Coupon claim for the engagement campaigns linked to a coupon pool
/// (SFY-28188). The same API exists in the Android and React Native SDKs.
public extension SegmentifyManager {
    /// Claims the coupon of a campaign the user played: one request with the
    /// campaign's claim token and the user id and session id events are sent
    /// with. Not sent through the event queue.
    ///
    /// When the token has expired it is exchanged once for a new one, and the
    /// claim is made once more with that. Anything that goes wrong (no session,
    /// no connection, an answer the SDK does not understand) answers
    /// UNAVAILABLE; show `ClaimCouponResult.fallbackText` then.
    ///
    /// - Parameters:
    ///   - token: `CouponCampaign.claimToken`, as it is.
    ///   - instanceId: `CouponCampaign.instanceId`; only for the log.
    ///   - completion: Called exactly once, on the main queue.
    func claimCoupon(token: String, instanceId: String, completion: @escaping (ClaimCouponResult) -> Void) {
        let finish: (ClaimCouponResult) -> Void = { result in
            SegmentifyLog.log("Coupon claim of campaign \(instanceId) answered \(result.result)")
            DispatchQueue.main.async { completion(result) }
        }
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let context = couponClaimContext() else {
            SegmentifyLog.log("Coupon claim of campaign \(instanceId) not sent: no token, configuration, user id or session id")
            finish(.unavailableResult)
            return
        }
        SegmentifyLog.log("Claiming the coupon of campaign \(instanceId)")

        func post(_ path: String, token: String, completion: @escaping ([String: Any]?) -> Void) {
            SegmentifyConnectionManager.sharedInstance.postPrivately(
                path: path,
                body: ["token": token, "userId": context.userId, "sessionId": context.sessionId],
                dataCenterUrl: context.dataCenterUrl,
                apiKey: context.apiKey,
                subdomain: context.subdomain,
                completion: completion
            )
        }

        post(SegmentifyConnectionManager.couponClaimPath, token: token) { answer in
            guard let parsed = ClaimCouponResult.parse(answer) else {
                finish(.unavailableResult)
                return
            }
            guard parsed.result.result == ClaimCouponResult.unavailable,
                  parsed.reason == ClaimCouponResult.tokenExpiredReason else {
                finish(parsed.result)
                return
            }
            // The token has expired: exchange it once, then claim once more.
            // A second TOKEN_EXPIRED is UNAVAILABLE like any other.
            post(SegmentifyConnectionManager.couponClaimTokenPath, token: token) { refreshed in
                guard refreshed?["result"] as? String == "TOKEN",
                      let newToken = refreshed?["claimToken"] as? String,
                      !newToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    finish(.unavailableResult)
                    return
                }
                post(SegmentifyConnectionManager.couponClaimPath, token: newToken) { retried in
                    finish(ClaimCouponResult.parse(retried)?.result ?? .unavailableResult)
                }
            }
        }
    }

    /// Puts a won coupon's code on the general pasteboard, for the "copy code"
    /// button of a coupon campaign.
    func copyCouponCode(_ code: String) {
        SegmentifyManager.writeCouponCode(code)
    }

    /// Where `copyCouponCode` writes. Tests replace it: reading the general
    /// pasteboard back in a test waits for the paste permission prompt, which
    /// nobody answers on CI.
    internal static var writeCouponCode: (String) -> Void = { code in
        UIPasteboard.general.string = code
    }
}
