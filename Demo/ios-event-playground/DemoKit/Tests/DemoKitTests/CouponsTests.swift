import XCTest
@testable import DemoKit

/// Holds the claims the screen made until a test answers them, and the codes it copied.
private final class FakeCouponClaims: CouponClaims {
    var claimed: [CouponOffer] = []
    var copied: [String] = []
    private var waiting: [(CouponClaimAnswer) -> Void] = []

    func claim(_ offer: CouponOffer, completion: @escaping (CouponClaimAnswer) -> Void) {
        claimed.append(offer)
        waiting.append(completion)
    }

    func copy(code: String) {
        copied.append(code)
    }

    /// Answers the oldest claim still waiting.
    func answer(_ answer: CouponClaimAnswer) {
        waiting.removeFirst()(answer)
    }
}

/// The Coupons screen: campaigns as the event responses bring them, one claim per campaign.
final class CouponsTests: XCTestCase {
    private let claims = FakeCouponClaims()
    private lazy var coupons = Coupons(claims: claims)

    private func offer(_ id: String, token: String = "token", type: String? = "POP_UP_BANNER_WHEEL") -> CouponOffer {
        CouponOffer(instanceId: id, type: type, claimToken: "\(token)-\(id)")
    }

    private func state(_ id: String) -> CouponClaimState? {
        coupons.entries.first { $0.id == id }?.state
    }

    // MARK: Delivery

    func testDeliveredCampaignsAreListedNewestFirstAndIdle() {
        coupons.receive([offer("a"), offer("b")])
        coupons.receive([offer("c")])

        XCTAssertEqual(coupons.entries.map(\.id), ["c", "a", "b"])
        XCTAssertEqual(coupons.entries.map(\.state), [.idle, .idle, .idle])
    }

    func testACampaignDeliveredAgainIsListedOnceAtTheTopWithTheNewToken() {
        coupons.receive([offer("a", token: "old"), offer("b")])
        coupons.receive([offer("a", token: "new"), offer("a", token: "newer")])

        XCTAssertEqual(coupons.entries.map(\.id), ["a", "b"])
        XCTAssertEqual(coupons.entries.first?.offer.claimToken, "new-a")
    }

    func testACampaignDeliveredAgainAfterItsClaimKeepsTheAnswer() {
        coupons.receive([offer("a", token: "old")])
        coupons.play("a")
        claims.answer(CouponClaimAnswer(result: "LOSE"))

        coupons.receive([offer("a", token: "new")])
        coupons.play("a")

        XCTAssertEqual(state("a"), .lost)
        XCTAssertEqual(claims.claimed.map(\.claimToken), ["old-a"])
    }

    func testClearForgetsEveryCampaign() {
        coupons.receive([offer("a")])

        coupons.clear()

        XCTAssertTrue(coupons.entries.isEmpty)
    }

    // MARK: Claim

    func testPlayingClaimsWithTheCampaignsTokenAndWaits() {
        coupons.receive([offer("a")])

        coupons.play("a")

        XCTAssertEqual(claims.claimed, [offer("a")])
        XCTAssertEqual(state("a"), .claiming)
    }

    func testAWinShowsTheCouponWithItsTextLinkAndExpiry() {
        coupons.receive([offer("a")])
        coupons.play("a")

        claims.answer(CouponClaimAnswer(result: "WIN", code: "SAVE20", couponUrl: "https://example.com/c", text: "20% off", expiresAt: 1_767_225_599_000))

        XCTAssertEqual(state("a"), .won(WonCoupon(
            code: "SAVE20",
            text: "20% off",
            couponUrl: URL(string: "https://example.com/c"),
            expiresAt: Date(timeIntervalSince1970: 1_767_225_599)
        )))
    }

    func testAWinWithoutACodeIsNotAvailable() {
        XCTAssertEqual(Coupons.state(of: CouponClaimAnswer(result: "WIN")), .unavailable("Offer not available"))
        XCTAssertEqual(Coupons.state(of: CouponClaimAnswer(result: "WIN", code: "")), .unavailable("Offer not available"))
    }

    func testALoseIsNoLuck() {
        coupons.receive([offer("a")])
        coupons.play("a")

        claims.answer(CouponClaimAnswer(result: "LOSE"))

        XCTAssertEqual(state("a"), .lost)
    }

    func testUnavailableShowsTheFallbackText() {
        XCTAssertEqual(Coupons.state(of: CouponClaimAnswer(result: "UNAVAILABLE", fallbackText: "Offer not available")), .unavailable("Offer not available"))
        XCTAssertEqual(Coupons.state(of: CouponClaimAnswer(result: "UNAVAILABLE", fallbackText: "Sold out")), .unavailable("Sold out"))
        XCTAssertEqual(Coupons.state(of: CouponClaimAnswer(result: "UNAVAILABLE")), .unavailable(Coupons.offerNotAvailableText))
        XCTAssertEqual(Coupons.state(of: CouponClaimAnswer(result: "MAYBE")), .unavailable(Coupons.offerNotAvailableText))
    }

    func testASecondTapWhileClaimingIsIgnored() {
        coupons.receive([offer("a")])

        coupons.play("a")
        coupons.play("a")

        XCTAssertEqual(claims.claimed.count, 1)
        XCTAssertEqual(state("a"), .claiming)
    }

    func testACampaignIsNotClaimedAgainAfterAnyAnswer() {
        let answers = [
            CouponClaimAnswer(result: "WIN", code: "SAVE20"),
            CouponClaimAnswer(result: "LOSE"),
            CouponClaimAnswer(result: "UNAVAILABLE", fallbackText: "Offer not available"),
        ]
        for (index, answer) in answers.enumerated() {
            let id = "campaign-\(index)"
            coupons.receive([offer(id)])
            coupons.play(id)
            claims.answer(answer)

            coupons.play(id)

            XCTAssertFalse(state(id)?.canClaim ?? true, answer.result)
        }
        XCTAssertEqual(claims.claimed.count, answers.count, "one claim per campaign")
    }

    func testAnAnswerForACampaignClearedMeanwhileIsDropped() {
        coupons.receive([offer("a")])
        coupons.play("a")
        coupons.clear()

        claims.answer(CouponClaimAnswer(result: "WIN", code: "SAVE20"))

        XCTAssertTrue(coupons.entries.isEmpty)
    }

    func testPlayingAnUnknownCampaignDoesNothing() {
        coupons.play("nope")

        XCTAssertTrue(claims.claimed.isEmpty)
    }

    // MARK: Copy

    func testCopyCopiesTheWonCode() {
        coupons.receive([offer("a")])
        coupons.play("a")
        claims.answer(CouponClaimAnswer(result: "WIN", code: "SAVE20"))

        XCTAssertTrue(coupons.copyCode("a"))

        XCTAssertEqual(claims.copied, ["SAVE20"])
    }

    func testThereIsNothingToCopyWithoutAWin() {
        coupons.receive([offer("a"), offer("b")])
        coupons.play("b")
        claims.answer(CouponClaimAnswer(result: "LOSE"))

        XCTAssertFalse(coupons.copyCode("a"))
        XCTAssertFalse(coupons.copyCode("b"))
        XCTAssertFalse(coupons.copyCode("nope"))
        XCTAssertTrue(claims.copied.isEmpty)
    }

    // MARK: Privacy

    func testPrintingAnOfferOrACouponShowsNeitherTheTokenNorTheCode() {
        let offer = CouponOffer(instanceId: "a", type: "POP_UP_BANNER_WHEEL", claimToken: "secret-token")
        let coupon = WonCoupon(code: "SECRET-CODE", text: "20% off", couponUrl: nil, expiresAt: nil)
        var dumped = ""
        dump(offer, to: &dumped)
        dump(coupon, to: &dumped)
        dump(CouponClaimState.won(coupon), to: &dumped)

        let printed = [
            String(describing: offer), String(reflecting: offer), "\(offer)",
            String(describing: coupon), String(reflecting: coupon), "\(CouponClaimState.won(coupon))",
            dumped,
        ]

        for text in printed {
            XCTAssertFalse(text.contains("secret-token"), text)
            XCTAssertFalse(text.contains("SECRET-CODE"), text)
        }
    }
}
