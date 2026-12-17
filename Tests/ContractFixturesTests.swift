import XCTest
@testable import Segmentify

/// SFY-28803: the response fixtures of docs/contract.md stay readable by this
/// SDK, so the contract and the code cannot drift apart unnoticed.
final class ContractFixturesTests: XCTestCase {
    private var manager: SegmentifyManager!

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
    }

    override func tearDown() {
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyTestSupport.resetTestNetworking()
        super.tearDown()
    }

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/contract"),
            "missing fixture \(name).json"
        )
        return try Data(contentsOf: url)
    }

    /// Answers every page view with `body`; other events get an empty response.
    private func servePageViews(_ body: Data) {
        MockURLProtocol.requestHandler = SegmentifyTestSupport.routeRequests { request in
            let response = SegmentifyTestSupport.httpResponse(for: request)
            if SegmentifyTestSupport.eventName(of: request) == "PAGE_VIEW" {
                return (response, body)
            }
            return (response, try SegmentifyTestSupport.jsonData(["responses": [[]]]))
        }
    }

    private struct Outcome {
        var recommendations: [RecommendationModel]?
        var errors: [SegmentifyError] = []
    }

    private func pageView() -> Outcome {
        let answered = expectation(description: "an answer")
        answered.assertForOverFulfill = true
        var outcome = Outcome()
        let page = PageModel()
        page.category = "Home Page"
        manager.sendPageView(
            segmentifyObject: page,
            callback: { recommendations in
                outcome.recommendations = recommendations
                answered.fulfill()
            },
            onError: { error in
                outcome.errors.append(error)
                answered.fulfill()
            }
        )
        wait(for: [answered], timeout: 15)
        return outcome
    }

    func testTheSuccessFixtureGivesItsRecommendation() throws {
        servePageViews(try fixture("add-events-success"))

        let outcome = pageView()

        XCTAssertTrue(outcome.errors.isEmpty, "\(outcome.errors)")
        let recommendation = try XCTUnwrap(outcome.recommendations?.first)
        XCTAssertEqual(recommendation.instanceId, "scn_contract_1")
        let productIds = Set((recommendation.products ?? []).compactMap(\.productId))
        XCTAssertTrue(productIds.isSuperset(of: ["s1", "p1"]), "\(productIds)")
    }

    func testTheRejectedFixtureIsReportedWithItsStatusCode() throws {
        servePageViews(try fixture("add-events-rejected"))

        let outcome = pageView()

        XCTAssertEqual(outcome.errors.first?.statusCode, "NO_USERID", "\(outcome.errors)")
    }
}
