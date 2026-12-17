import XCTest
@testable import Segmentify

/// The impression and the widget view the SDK reports by itself for an
/// instant search answer. The backend keeps a report per campaign,
/// BEFORE_SEARCH for the box before a query and SEARCH for the results of
/// one, so the views name the campaign of the answer; an answer without a
/// campaign shows nothing of one and reports nothing.
final class SearchViewsTests: XCTestCase {
    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var interactions: [[String: Any]] = []
    private var pageViews: [String] = []
    /// What the server puts into the inner list of "search" for a SEARCH event.
    private var searchItems: [[String: Any]] = []

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        manager.testingClearNetworkSession()
        manager.testingResetSearchResponses()
        interactions = []
        pageViews = []
        searchItems = []
        MockURLProtocol.requestHandler = { [unowned self] request in
            if (request.url?.absoluteString ?? "").contains("/get/key") {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            let body = SegmentifyTestSupport.requestBody(of: request) ?? [:]
            self.lock.lock()
            let items = self.searchItems
            switch body["name"] as? String {
            case "INTERACTION": self.interactions.append(body)
            case "PAGE_VIEW": self.pageViews.append(body["category"] as? String ?? "")
            default: break
            }
            self.lock.unlock()
            if body["name"] as? String == "SEARCH" {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["search": [items]] as [String: Any]))
            }
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.emptyEventResponse())
        }
    }

    override func tearDown() {
        waitUntil("the session request to finish") { self.manager.testingIsSessionRequestIdle }
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyTestSupport.clearSessionDefaults()
        super.tearDown()
    }

    private func answer(with items: [[String: Any]]) {
        lock.lock()
        searchItems = items
        lock.unlock()
    }

    /// "type instanceId interactionId" of every interaction that arrived, sorted.
    private func views() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return interactions.map {
            "\($0["type"] as? String ?? "nil") \($0["instanceId"] as? String ?? "nil") \($0["interactionId"] as? String ?? "nil")"
        }.sorted()
    }

    private func search(_ query: String) {
        let page = SearchPageModel()
        page.query = query
        var answered = false
        manager.sendSearchPageView(segmentifyObject: page) { _ in answered = true }
        waitUntil("the answer to the search '\(query)'") { answered }
    }

    /// Sends a page view and waits for it: events are sent one after the
    /// other, so once it arrived a view of the search would have too.
    private func sendAPageViewAndWaitForIt() {
        let page = PageModel()
        page.category = "After The Search"
        manager.sendPageView(segmentifyObject: page) { _ in }
        waitUntil("the page view after the search", state: { "views so far: \(self.views())" }) {
            self.lock.lock()
            defer { self.lock.unlock() }
            return self.pageViews.contains("After The Search")
        }
    }

    func testTheViewsOfTheBoxBeforeAQueryBelongToTheBeforeSearchCampaign() {
        answer(with: [["products": [[String: Any]](), "campaign": ["instanceId": "BEFORE_SEARCH"]]])

        search("")

        waitUntil("the impression and the widget view", state: { "views: \(self.views())" }) { self.views().count == 2 }
        XCTAssertEqual(views(), ["impression BEFORE_SEARCH static", "widget-view BEFORE_SEARCH static"])
    }

    func testTheViewsOfTheResultsOfAQueryBelongToTheSearchCampaign() {
        answer(with: [["products": [[String: Any]](), "campaign": ["instanceId": "SEARCH"]]])

        search("shoes")

        waitUntil("the impression and the widget view", state: { "views: \(self.views())" }) { self.views().count == 2 }
        XCTAssertEqual(views(), ["impression SEARCH static", "widget-view SEARCH static"])
    }

    /// What a visitor in the control group gets: an answer with nothing in it.
    func testAnEmptyAnswerReportsNoViews() {
        answer(with: [])

        search("shoes")
        sendAPageViewAndWaitForIt()

        XCTAssertEqual(views(), [], "no campaign answered, so nothing was seen")
    }

    func testAnAnswerWhoseCampaignHasNoIdReportsNoViews() {
        answer(with: [["products": [[String: Any]](), "campaign": ["name": "Searchbox"]]])

        search("shoes")
        sendAPageViewAndWaitForIt()

        XCTAssertEqual(views(), [])
    }

    func testAnAnswerWhoseCampaignHasABlankIdReportsNoViews() {
        answer(with: [["products": [[String: Any]](), "campaign": ["instanceId": " "]]])

        search("shoes")
        sendAPageViewAndWaitForIt()

        XCTAssertEqual(views(), [])
    }

    /// The trigger of a faceted search says what made the app ask; the
    /// backend's search Insights count only new searches ("keyword").
    func testAFacetedSearchIsANewSearchUnlessTheAppSaysOtherwise() {
        XCTAssertEqual(SearchFacetPageModel().trigger, "keyword")
    }
}
