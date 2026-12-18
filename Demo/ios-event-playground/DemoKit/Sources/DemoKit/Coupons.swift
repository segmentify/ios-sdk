import Combine
import Foundation

/// An engagement campaign linked to a coupon pool (scratch card, wheel of
/// fortune, countdown), as the SDK hands it to the app. The app target builds
/// it from the SDK's `CouponCampaign`.
///
/// The claim token is as good as the coupon: it is only handed back to the
/// SDK, and printing an offer shows `<redacted>` in its place.
public struct CouponOffer: Identifiable, Equatable {
    public let instanceId: String
    /// For example `POP_UP_BANNER_WHEEL`; nil when the backend sent none.
    public let type: String?
    public let claimToken: String

    public var id: String { instanceId }

    public init(instanceId: String, type: String?, claimToken: String) {
        self.instanceId = instanceId
        self.type = type
        self.claimToken = claimToken
    }
}

extension CouponOffer: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "CouponOffer(instanceId=\(instanceId), type=\(type ?? "nil"), claimToken=<redacted>)"
    }

    public var debugDescription: String { description }

    public var customMirror: Mirror {
        Mirror(self, children: ["instanceId": instanceId, "type": type as Any, "claimToken": "<redacted>"], displayStyle: .struct)
    }
}

/// The SDK's answer to a claim, field by field as `ClaimCouponResult` has it.
public struct CouponClaimAnswer: Equatable {
    public let result: String
    public let code: String?
    public let couponUrl: String?
    /// The coupon's text, as set in the panel (the SDK's `description`).
    public let text: String?
    /// Milliseconds since 1970.
    public let expiresAt: Int64?
    /// What to show when the result is UNAVAILABLE.
    public let fallbackText: String?

    public init(result: String, code: String? = nil, couponUrl: String? = nil, text: String? = nil, expiresAt: Int64? = nil, fallbackText: String? = nil) {
        self.result = result
        self.code = code
        self.couponUrl = couponUrl
        self.text = text
        self.expiresAt = expiresAt
        self.fallbackText = fallbackText
    }
}

/// A coupon the user won. Printing it does not show the code.
public struct WonCoupon: Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let code: String
    /// The coupon's text, as set in the panel.
    public let text: String?
    public let couponUrl: URL?
    public let expiresAt: Date?

    public init(code: String, text: String?, couponUrl: URL?, expiresAt: Date?) {
        self.code = code
        self.text = text
        self.couponUrl = couponUrl
        self.expiresAt = expiresAt
    }

    public var description: String { "WonCoupon(code=<redacted>)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["code": "<redacted>"], displayStyle: .struct) }
}

/// Where a campaign's claim stands.
public enum CouponClaimState: Equatable {
    case idle
    case claiming
    case won(WonCoupon)
    case lost
    /// The text to show: the SDK's fallback text.
    case unavailable(String)

    /// Whether the campaign can still be played. A claim token is single-use:
    /// once a claim has answered, whatever the answer, it is not sent again.
    public var canClaim: Bool { self == .idle }
}

/// One campaign on the Coupons screen.
public struct CouponEntry: Identifiable, Equatable {
    public let offer: CouponOffer
    public internal(set) var state: CouponClaimState

    public var id: String { offer.instanceId }
}

/// What the Coupons screen asks of the SDK. The app's implementation calls
/// `claimCoupon` and `copyCouponCode`; neither writes the token or the code
/// anywhere else.
public protocol CouponClaims: AnyObject {
    /// `completion` is called once, on the main thread.
    func claim(_ offer: CouponOffer, completion: @escaping (CouponClaimAnswer) -> Void)
    func copy(code: String)
}

/// The coupon campaigns the event responses brought, newest first, and where
/// each one's claim stands. Used from the main thread only.
public final class Coupons: ObservableObject {
    /// What UNAVAILABLE shows when the SDK gives no text; the SDK's own text.
    public static let offerNotAvailableText = "Offer not available"

    @Published public private(set) var entries: [CouponEntry] = []

    private let claims: CouponClaims

    public init(claims: CouponClaims) {
        self.claims = claims
    }

    /// The campaigns of one event response. Each goes to the top; a campaign
    /// already listed (the same instance id) keeps its claim, and takes the new
    /// token only when it has not been played.
    public func receive(_ offers: [CouponOffer]) {
        var seen = Set<String>()
        let new = offers.filter { seen.insert($0.instanceId).inserted }
        var arrived: [CouponEntry] = []
        for offer in new {
            if let old = entries.first(where: { $0.id == offer.instanceId }) {
                arrived.append(old.state == .idle ? CouponEntry(offer: offer, state: .idle) : old)
            } else {
                arrived.append(CouponEntry(offer: offer, state: .idle))
            }
        }
        entries = arrived + entries.filter { !seen.contains($0.id) }
    }

    /// Plays a campaign: claims its coupon. Ignored while a claim is on its
    /// way, and once one has answered.
    public func play(_ instanceId: String) {
        guard let index = entries.firstIndex(where: { $0.id == instanceId }), entries[index].state.canClaim else {
            return
        }
        entries[index].state = .claiming
        claims.claim(entries[index].offer) { [weak self] answer in
            self?.finish(instanceId, with: answer)
        }
    }

    /// Copies a won coupon's code; false when the campaign has none.
    @discardableResult
    public func copyCode(_ instanceId: String) -> Bool {
        guard case .won(let coupon)? = entries.first(where: { $0.id == instanceId })?.state else {
            return false
        }
        claims.copy(code: coupon.code)
        return true
    }

    /// Forgets every campaign: for "start over".
    public func clear() {
        entries.removeAll()
    }

    /// The state an answer of the SDK stands for. A WIN without a code cannot
    /// be used, so it shows as not available.
    public static func state(of answer: CouponClaimAnswer) -> CouponClaimState {
        switch answer.result {
        case "WIN":
            guard let code = answer.code, !code.isEmpty else {
                return .unavailable(answer.fallbackText ?? offerNotAvailableText)
            }
            return .won(WonCoupon(
                code: code,
                text: answer.text,
                couponUrl: answer.couponUrl.flatMap(URL.init(string:)),
                expiresAt: answer.expiresAt.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) }
            ))
        case "LOSE":
            return .lost
        default:
            return .unavailable(answer.fallbackText ?? offerNotAvailableText)
        }
    }

    /// Only a claim on its way can finish: a campaign cleared meanwhile stays gone.
    private func finish(_ instanceId: String, with answer: CouponClaimAnswer) {
        guard let index = entries.firstIndex(where: { $0.id == instanceId }), entries[index].state == .claiming else {
            return
        }
        entries[index].state = Coupons.state(of: answer)
    }
}
