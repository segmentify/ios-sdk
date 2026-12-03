import XCTest
@testable import Segmentify

/// SFY-29151: a basket step or birth date the backend cannot read makes it
/// reject the whole call, so the SDK only sends forms it accepts
/// (commons BasketOperationsStepValue; UserOperations.birthDate, dd.MM.yyyy).
final class EventFieldRulesTests: XCTestCase {
    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var bodies: [[String: Any]] = []
    private var originalStorage: KeychainStorage!

    override func setUp() {
        super.setUp()
        // User events store the e-mail and username; keep them out of the simulator's Keychain.
        originalStorage = SegmentifyIdentity.storage
        SegmentifyIdentity.storage = InMemoryKeychain()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        MockURLProtocol.requestHandler = SegmentifyTestSupport.routeRequests { [unowned self] request in
            if let body = SegmentifyTestSupport.requestBody(of: request) {
                self.lock.lock()
                self.bodies.append(body)
                self.lock.unlock()
            }
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["statusCode": "SUCCESS", "responses": [[]]]))
        }
    }

    override func tearDown() {
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyIdentity.storage = originalStorage
        super.tearDown()
    }

    /// The user events sent so far for the user with this e-mail address.
    private func userEvents(for email: String) -> [[String: Any]] {
        sent("USER_OPERATIONS").filter { $0["email"] as? String == email }
    }

    /// The bodies of the events named `name` sent so far.
    private func sent(_ name: String) -> [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return bodies.filter { $0["name"] as? String == name }
    }

    // MARK: Basket step

    func testTheBackendsBasketStepsAreKept() {
        for step in ["add", "remove", "clear"] {
            XCTAssertEqual(SegmentifyEventFields.basketStep(step), step)
        }
    }

    func testABasketStepInAnotherCaseOrWithSpacesIsPutRight() {
        XCTAssertEqual(SegmentifyEventFields.basketStep("ADD"), "add")
        XCTAssertEqual(SegmentifyEventFields.basketStep(" Remove "), "remove")
    }

    func testAnythingElseIsNotABasketStep() {
        XCTAssertNil(SegmentifyEventFields.basketStep("wishlist"))
        XCTAssertNil(SegmentifyEventFields.basketStep(""))
        XCTAssertNil(SegmentifyEventFields.basketStep(nil))
    }

    func testABasketEventIsSentWithTheStepTheBackendKnows() {
        manager.sendAddOrRemoveBasket(basketStep: "ADD", productID: "p1", quantity: 1, price: 10)

        waitUntil("the basket event") { !self.sent("BASKET_OPERATIONS").isEmpty }

        XCTAssertEqual(sent("BASKET_OPERATIONS").first?["step"] as? String, "add")
    }

    func testABasketEventWithAnUnknownStepIsNotSent() {
        manager.sendAddOrRemoveBasket(basketStep: "wishlist", productID: "p1", quantity: 1, price: 10)
        let basket = BasketModel()
        basket.step = "wishlist"
        basket.productId = "p2"
        basket.quantity = 1
        manager.sendAddOrRemoveBasket(segmentifyObject: basket)
        // A later, valid event shows the two above had their chance to be sent.
        manager.sendAddOrRemoveBasket(basketStep: "remove", productID: "p3", quantity: 1, price: 10)

        waitUntil("the valid basket event") { self.sent("BASKET_OPERATIONS").contains { $0["productId"] as? String == "p3" } }

        XCTAssertEqual(sent("BASKET_OPERATIONS").compactMap { $0["productId"] as? String }, ["p3"], "the backend would reject the whole call")
    }

    // MARK: Birth date

    func testABirthDateInTheBackendsFormIsKept() {
        XCTAssertEqual(SegmentifyEventFields.birthDate("17.05.1990"), "17.05.1990")
        XCTAssertEqual(SegmentifyEventFields.birthDate(" 17.05.1990 "), "17.05.1990")
    }

    func testAnIsoBirthDateIsConverted() {
        XCTAssertEqual(SegmentifyEventFields.birthDate("1990-05-17"), "17.05.1990")
        XCTAssertEqual(SegmentifyEventFields.birthDate("2000-02-29"), "29.02.2000")
    }

    func testWhatIsNotADateIsNotABirthDate() {
        for value in ["31.02.1990", "1990-02-31", "17/05/1990", "05.17.1990", "1990", "17.5.90", "yesterday", "", "01.01.0000", "0000-01-01"] {
            XCTAssertNil(SegmentifyEventFields.birthDate(value), "accepted \"\(value)\"")
        }
        XCTAssertNil(SegmentifyEventFields.birthDate(nil))
    }

    func testAUserUpdateCarriesTheBirthDateInTheBackendsForm() {
        let user = UserModel()
        user.email = "user@example.com"
        user.birthdate = "1990-05-17"
        manager.sendUserUpdate(segmentifyObject: user)

        waitUntil("the user event") { !self.sent("USER_OPERATIONS").isEmpty }

        XCTAssertEqual(sent("USER_OPERATIONS").first?["birthDate"] as? String, "17.05.1990")
    }

    func testAUserRegisterCarriesTheBirthDate() {
        manager.sendUserRegister(username: "jane", fullName: nil, email: "user@example.com", mobilePhone: nil, gender: nil, age: nil, birthdate: "17.05.1990")

        waitUntil("the user event") { !self.sent("USER_OPERATIONS").isEmpty }

        XCTAssertEqual(sent("USER_OPERATIONS").first?["birthDate"] as? String, "17.05.1990")
    }

    func testAUserEventWithAnUnreadableBirthDateIsSentWithoutIt() {
        let user = UserModel()
        user.email = "user@example.com"
        user.birthdate = "17/05/1990"
        manager.sendUserUpdate(segmentifyObject: user)

        waitUntil("the user event") { !self.sent("USER_OPERATIONS").isEmpty }

        let body = sent("USER_OPERATIONS").first ?? [:]
        XCTAssertNil(body["birthDate"], "the backend would reject the whole call")
        XCTAssertEqual(body["email"] as? String, "user@example.com")
    }

    func testAnUnreadableBirthDateIsNotWrittenToTheLog() {
        var lines: [String] = []
        let originalSink = SegmentifyLog.sink
        SegmentifyLog.sink = { lines.append($0) }
        _ = SegmentifyManager.logStatus(isVisible: true)
        defer {
            _ = SegmentifyManager.logStatus(isVisible: false)
            SegmentifyLog.sink = originalSink
        }
        let request = SegmentifyRegisterRequest()
        request.eventName = "USER_OPERATIONS"
        request.birthdate = "17/05/1990"

        _ = request.toDictionary()

        XCTAssertTrue(lines.contains { $0.contains("birthDate") }, "the app's developer is not told: \(lines)")
        XCTAssertFalse(lines.contains { $0.contains("17/05/1990") }, "a user's birth date is in the log: \(lines)")
    }

    func testABirthDateIsNotCarriedOverToTheNextUsersEvent() {
        let first = UserModel()
        first.email = "first@example.com"
        first.birthdate = "17.05.1990"
        manager.sendUserUpdate(segmentifyObject: first)
        waitUntil("the first user event") { !self.userEvents(for: "first@example.com").isEmpty }

        let second = UserModel()
        second.email = "second@example.com"
        manager.sendUserLogin(segmentifyObject: second)
        waitUntil("the second user event") { !self.userEvents(for: "second@example.com").isEmpty }

        XCTAssertEqual(userEvents(for: "first@example.com").first?["birthDate"] as? String, "17.05.1990")
        XCTAssertNil(userEvents(for: "second@example.com").first?["birthDate"], "the first user's birth date was sent for the second user")
    }
}
