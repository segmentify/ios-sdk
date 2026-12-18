import XCTest
// Not @testable on purpose: this file sees the SDK as an app does, so what
// it reads must be public. A field that is not fails the build of the tests.
import Segmentify

final class PublicApiTests: XCTestCase {
    /// Found while building the demo's search screen: an app has to name the
    /// search campaign when it reports a tapped result (sendSearchClickView),
    /// and could not read it from the answer.
    func testAnAppCanReadTheSearchCampaignOfAnAnswer() {
        let campaign = SearchCampaignModel(
            instanceId: "inst-search",
            name: "Search box",
            status: "ACTIVE",
            devices: ["IOS"],
            searchDelay: 300,
            minCharacterCount: 3,
            searchUrlPrefix: "/search?q=",
            mobileItemCount: 5,
            stringSearchAssetTextMap: [:]
        )
        let answer = SearchModel()
        answer.campaign = campaign

        XCTAssertEqual(answer.campaign?.instanceId, "inst-search")
        XCTAssertEqual(answer.campaign?.name, "Search box")
        XCTAssertEqual(answer.campaign?.status, "ACTIVE")
        XCTAssertEqual(answer.campaign?.devices ?? [], ["IOS"])
        XCTAssertEqual(answer.campaign?.searchDelay, 300)
        XCTAssertEqual(answer.campaign?.minCharacterCount, 3)
        XCTAssertEqual(answer.campaign?.searchUrlPrefix, "/search?q=")
        XCTAssertEqual(answer.campaign?.mobileItemCount, 5)
        XCTAssertTrue(answer.campaign?.stringSearchAssetTextMap.isEmpty ?? false)
    }

    /// The campaign's texts for the search box, per language.
    func testAnAppCanReadTheSearchBoxTexts() {
        let texts = SearchAssetTextModel()
        texts.popularProductsText = "Popular products"
        texts.mobileCancelText = "Cancel"
        texts.notFoundText = "Nothing found"

        XCTAssertEqual([texts.popularProductsText, texts.mobileCancelText, texts.notFoundText], ["Popular products", "Cancel", "Nothing found"])
    }

    /// SFY-28188: an app reads the coupon campaigns of an event response,
    /// claims a coupon and reads the answer.
    func testAnAppCanUseTheCouponClaim() {
        let campaign = CouponCampaign(instanceId: "inst-1", type: "POP_UP_BANNER_COUNTDOWN", claimToken: "token-1")
        XCTAssertEqual([campaign.instanceId, campaign.type, campaign.claimToken], ["inst-1", "POP_UP_BANNER_COUNTDOWN", "token-1"])

        let won = ClaimCouponResult(result: ClaimCouponResult.win, sliceId: "s1", code: "SAVE20", couponUrl: "https://example.com", description: "20% off", expiresAt: 1_767_225_599_000)
        XCTAssertEqual([won.result, won.sliceId, won.code, won.couponUrl, won.description], ["WIN", "s1", "SAVE20", "https://example.com", "20% off"])
        XCTAssertEqual(won.expiresAt, 1_767_225_599_000)
        XCTAssertNil(won.fallbackText)
        XCTAssertEqual(ClaimCouponResult(result: ClaimCouponResult.unavailable).fallbackText, ClaimCouponResult.offerNotAvailableText)
        XCTAssertEqual(ClaimCouponResult.lose, "LOSE")

        let manager = SegmentifyManager.sharedManager()
        let previous = manager.couponCampaignHandler
        manager.couponCampaignHandler = { (_: [CouponCampaign]) in }
        XCTAssertNotNil(manager.couponCampaignHandler)
        manager.couponCampaignHandler = previous
        let claim: (String, String, @escaping (ClaimCouponResult) -> Void) -> Void = manager.claimCoupon(token:instanceId:completion:)
        let copy: (String) -> Void = manager.copyCouponCode
        _ = (claim, copy)
    }
}
