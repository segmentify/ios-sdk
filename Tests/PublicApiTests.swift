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
}
