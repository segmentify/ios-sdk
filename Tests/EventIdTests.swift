import XCTest
@testable import Segmentify

/// SFY-30720: every event carries an `eventId`, a new one for each event and
/// the same one on each retry of it.
///
/// The backend drops a basket or checkout event whose id it has already seen,
/// whatever its step. Two events under one id would lose the second one, which
/// for a checkout is the purchase; a retry under a new id would count twice.
///
/// Every test goes through the public API and reads what the server received.
final class EventIdTests: XCTestCase {
    private var manager: SegmentifyManager!
    private var originalStorage: KeychainStorage!
    private let lock = NSLock()
    private var bodies: [[String: Any]] = []
    /// How many events the server still answers with HTTP 500.
    private var eventsToFail = 0

    override func setUp() {
        super.setUp()
        originalStorage = SegmentifyIdentity.storage
        SegmentifyIdentity.storage = InMemoryKeychain()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        bodies = []
        eventsToFail = 0
        MockURLProtocol.requestHandler = { [unowned self] request in
            if request.url?.absoluteString.contains("/get/key") == true {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            self.lock.lock()
            defer { self.lock.unlock() }
            if let body = SegmentifyTestSupport.requestBody(of: request) {
                self.bodies.append(body)
            }
            if self.eventsToFail > 0 {
                self.eventsToFail -= 1
                return (SegmentifyTestSupport.httpResponse(for: request, statusCode: 500), Data())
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
        SegmentifyIdentity.storage = originalStorage
        super.tearDown()
    }

    // MARK: Helpers

    private func sent(_ name: String) -> [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return bodies.filter { $0["name"] as? String == name }
    }

    /// Waits until `count` events called `name` arrived, and a little longer
    /// for any that should not.
    private func received(_ count: Int, _ name: String, file: StaticString = #filePath, line: UInt = #line) -> [[String: Any]] {
        waitUntil("\(count) \(name) event(s)") { self.sent(name).count >= count }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        let events = sent(name)
        XCTAssertEqual(events.count, count, "\(name) events received: \(events)", file: file, line: line)
        return events
    }

    /// The ids of `events`, once each is known to be one the backend accepts.
    private func ids(_ events: [[String: Any]], file: StaticString = #filePath, line: UInt = #line) -> [String] {
        events.map { event in
            let id = event["eventId"] as? String ?? ""
            let isUuid = id.range(of: "^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", options: .regularExpression) != nil
            XCTAssertTrue(isUuid, "not a lower-case UUID: \"\(id)\" in \(event)", file: file, line: line)
            return id
        }
    }

    private func checkout() -> CheckoutModel {
        let checkout = CheckoutModel()
        checkout.totalPrice = 10
        checkout.productList = [["productId": "p1", "price": 10, "quantity": 1]]
        return checkout
    }

    private func addToBasket() {
        manager.sendAddOrRemoveBasket(basketStep: "add", productID: "p1", quantity: 1, price: 10)
    }

    // MARK: Tests

    /// The checkout as the SDK's guide shows it: one model for all four steps.
    func testEveryStepOfACheckoutSentFromOneModelHasItsOwnId() {
        manager.testingPrepareNetworkSession()
        let checkout = checkout()

        manager.sendViewBasket(segmentifyObject: checkout) { _ in }
        manager.sendCustomerInformation(segmentifyObject: checkout) { _ in }
        manager.sendPaymentInformation(segmentifyObject: checkout) { _ in }
        checkout.orderNo = "order-1"
        manager.sendPurchase(segmentifyObject: checkout) { _ in }

        let events = received(4, "CHECKOUT")
        XCTAssertEqual(Set(events.compactMap { $0["step"] as? String }), ["view-basket", "customer-info", "payment-info", "purchase"])
        XCTAssertEqual(Set(ids(events)).count, 4)
    }

    func testTheProductsInsideAnEventHaveNoIdOfTheirOwn() {
        manager.testingPrepareNetworkSession()

        manager.sendViewBasket(segmentifyObject: checkout()) { _ in }

        let events = received(1, "CHECKOUT")
        _ = ids(events)
        let products = events.first?["productList"] as? [[String: Any]] ?? []
        XCTAssertEqual(products.count, 1)
        XCTAssertNil(products.first?["eventId"])
    }

    func testTheSameBasketEventSentTwiceIsTwoEvents() {
        manager.testingPrepareNetworkSession()

        addToBasket()
        addToBasket()

        XCTAssertEqual(Set(ids(received(2, "BASKET_OPERATIONS"))).count, 2)
    }

    func testEveryRetryOfAnEventKeepsItsId() {
        manager.testingPrepareNetworkSession()
        eventsToFail = 3

        addToBasket()

        XCTAssertEqual(Set(ids(received(4, "BASKET_OPERATIONS"))).count, 1)
    }

    func testEventsThatWaitedForASessionHaveTheirOwnId() {
        manager.testingClearNetworkSession()

        addToBasket()
        addToBasket()

        XCTAssertEqual(Set(ids(received(2, "BASKET_OPERATIONS"))).count, 2)
    }

    /// Searches leave through their own functions, with and without a session.
    func testEverySearchHasItsOwnId() {
        func sendBothSearches() {
            let page = SearchPageModel()
            page.query = "shoes"
            manager.sendSearchPageView(segmentifyObject: page) { _ in }
            let faceted = SearchFacetPageModel()
            faceted.query = "shoes"
            manager.sendFacetedSearchPageView(segmentifyObject: faceted) { _ in }
        }

        manager.testingClearNetworkSession()
        sendBothSearches()
        let first = ids(received(2, "SEARCH"))
        manager.testingPrepareNetworkSession()
        sendBothSearches()
        let all = ids(received(4, "SEARCH"))

        XCTAssertEqual(Set(first).count, 2)
        XCTAssertEqual(Set(all).count, 4)
    }

    func testEveryCdpEventHasItsOwnId() {
        manager.testingPrepareNetworkSession()

        manager.identifyUser(["email": "event-id@example.com"])
        manager.identifyUser(["email": "event-id-2@example.com"])

        XCTAssertEqual(Set(ids(received(2, "USER_IDENTIFY"))).count, 2)
    }
}
