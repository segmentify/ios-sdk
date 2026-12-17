import XCTest
@testable import Segmentify

/// SFY-28804: an event carries what its own call gave it, and nothing of the
/// events sent before it.
///
/// Every test first sends "rich" events whose optional values all contain the
/// word `leak`, then one minimal event, and checks that the minimal event's
/// body does not contain that word.
final class EventIndependenceTests: XCTestCase {
    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var bodies: [[String: Any]] = []
    private var originalStorage: KeychainStorage!

    private let products: [Any] = [["productId": "p1", "price": 10, "quantity": 1]]
    private let leakParams: [String: AnyObject] = ["leakKey": "leak-param" as AnyObject]

    override func setUp() {
        super.setUp()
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

    // MARK: Helpers

    /// The first sent body that `matches`, once it has been sent.
    private func body(_ what: String, where matches: @escaping ([String: Any]) -> Bool) -> [String: Any] {
        func find() -> [String: Any]? {
            lock.lock()
            defer { lock.unlock() }
            return bodies.first(where: matches)
        }
        waitUntil(what) { find() != nil }
        return find() ?? [:]
    }

    private func named(_ name: String, _ key: String, _ value: String) -> ([String: Any]) -> Bool {
        return { $0["name"] as? String == name && $0[key] as? String == value }
    }

    private func assertNothingLeaked(into body: [String: Any], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(body.isEmpty, "the event was not sent", file: file, line: line)
        let leaked = body.filter { "\($0.value)".contains("leak") || "\($0.key)".contains("leak") }
        XCTAssertTrue(leaked.isEmpty, "values of earlier events were sent with this one: \(leaked)", file: file, line: line)
    }

    /// One event of every kind with every optional value set.
    private func sendRichEvents() {
        manager.sendPageView(category: "Rich Page", subCategory: "leak-sub", recommendIds: ["leak-rec"], lang: nil, params: leakParams) { _ in }
        _ = body("the rich page view", where: named("PAGE_VIEW", "category", "Rich Page"))

        manager.sendCustomEvent(type: "rich-type", params: leakParams, lang: nil) { _ in }
        _ = body("the rich custom event", where: named("CUSTOM_EVENT", "type", "rich-type"))

        manager.sendProductView(productID: "rich-product", title: "Rich", category: ["leak-category"], price: 20, brand: "leak-brand", inStock: true as AnyObject, url: "https://shop.example/leak-url", image: "https://shop.example/leak.jpg", imageXS: "leak-xs", imageS: "leak-s", imageM: "leak-m", imageL: "leak-l", imageXL: "leak-xl", gender: "leak-gender", colors: ["leak-color"], sizes: ["leak-size"], labels: ["leak-label"], noUpdate: nil, lang: nil, params: leakParams, region: nil) { _ in }
        _ = body("the rich product view", where: named("PRODUCT_VIEW", "productId", "rich-product"))

        manager.sendPurchase(totalPrice: 111, productList: products, orderNo: "leak-order", lang: nil, params: leakParams) { _ in }
        _ = body("the rich purchase", where: { $0["name"] as? String == "CHECKOUT" && $0["orderNo"] as? String == "leak-order" })

        manager.sendUserUpdate(username: "leak-user", fullName: "leak-name", email: "leak@example.com", mobilePhone: "leak-phone", gender: "leak-gender", age: "leak-age", birthdate: nil, isRegistered: nil, isLogin: nil)
        _ = body("the rich user update", where: named("USER_OPERATIONS", "email", "leak@example.com"))
    }

    // MARK: Tests

    func testAPageViewCarriesOnlyItsOwnValues() {
        sendRichEvents()

        manager.sendPageView(category: "Minimal Page", subCategory: nil, recommendIds: nil, lang: nil, params: nil) { _ in }

        assertNothingLeaked(into: body("the minimal page view", where: named("PAGE_VIEW", "category", "Minimal Page")))
    }

    func testACustomEventCarriesOnlyItsOwnValues() {
        sendRichEvents()

        manager.sendCustomEvent(type: "minimal-type", params: nil, lang: nil) { _ in }

        assertNothingLeaked(into: body("the minimal custom event", where: named("CUSTOM_EVENT", "type", "minimal-type")))
    }

    func testAProductViewCarriesOnlyItsOwnValues() {
        sendRichEvents()

        manager.sendProductView(productID: "minimal-product", title: "Minimal", category: ["Plain"], price: 10, brand: nil, inStock: nil, url: "https://shop.example/plain", image: "https://shop.example/plain.jpg", imageXS: nil, imageS: nil, imageM: nil, imageL: nil, imageXL: nil, gender: nil, colors: nil, sizes: nil, labels: nil, noUpdate: nil, lang: nil, params: nil, region: nil) { _ in }

        assertNothingLeaked(into: body("the minimal product view", where: named("PRODUCT_VIEW", "productId", "minimal-product")))
    }

    func testABasketEventCarriesOnlyItsOwnValues() {
        sendRichEvents()

        manager.sendAddOrRemoveBasket(basketStep: "add", productID: "minimal-basket-product", quantity: 1, price: nil)

        assertNothingLeaked(into: body("the minimal basket event", where: named("BASKET_OPERATIONS", "productId", "minimal-basket-product")))
    }

    func testEveryCheckoutStepCarriesOnlyItsOwnValues() {
        sendRichEvents()

        manager.sendViewBasket(totalPrice: 201, productList: products, currency: nil, lang: nil, params: nil) { _ in }
        manager.sendCustomerInformation(totalPrice: 202, productList: products, lang: nil, params: nil) { _ in }
        manager.sendPaymentInformation(totalPrice: 203, productList: products, lang: nil, params: nil) { _ in }
        manager.sendPurchase(totalPrice: 204, productList: products, orderNo: nil, lang: nil, params: nil) { _ in }

        for totalPrice in [201, 202, 203, 204] {
            let checkout = body("the checkout with total \(totalPrice)", where: { $0["name"] as? String == "CHECKOUT" && ($0["totalPrice"] as? NSNumber)?.intValue == totalPrice })
            assertNothingLeaked(into: checkout)
        }
    }

    func testAUserEventCarriesOnlyItsOwnValues() {
        sendRichEvents()

        manager.sendUserLogin(username: nil, email: "minimal@example.com")

        assertNothingLeaked(into: body("the minimal login", where: named("USER_OPERATIONS", "email", "minimal@example.com")))
    }

    func testAPurchaseCarriesItsOrderNumberWithNoBasketEventBeforeIt() {
        manager.sendPurchase(totalPrice: 301, productList: products, orderNo: "order-42", lang: nil, params: nil) { _ in }

        let purchase = body("the purchase", where: { $0["name"] as? String == "CHECKOUT" && ($0["totalPrice"] as? NSNumber)?.intValue == 301 })
        XCTAssertEqual(purchase["orderNo"] as? String, "order-42")
        XCTAssertEqual(purchase["step"] as? String, "purchase")
    }

    func testAnEventKeepsTheLanguageSetByAnEarlierEvent() {
        manager.sendPageView(category: "Language Page", subCategory: nil, recommendIds: nil, lang: "TR", params: nil) { _ in }
        _ = body("the page view that sets the language", where: named("PAGE_VIEW", "category", "Language Page"))

        manager.sendPageView(category: "Next Page", subCategory: nil, recommendIds: nil, lang: nil, params: nil) { _ in }

        let next = body("the next page view", where: named("PAGE_VIEW", "category", "Next Page"))
        XCTAssertEqual(next["lang"] as? String, "TR", "the language an app sets once must stay for later events")
    }
}
