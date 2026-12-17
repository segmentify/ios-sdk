import XCTest
@testable import Segmentify

final class CheckoutCouponTests: XCTestCase {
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

    func testPurchaseCarriesCouponAndOrderNo() {
        let checkout = makeCheckout(orderNo: "ORDER-1", coupon: "SAVE10")

        let sentRequest = captureEvent {
            self.manager.sendPurchase(segmentifyObject: checkout) { _ in }
        }

        XCTAssertEqual(sentRequest["name"] as? String, "CHECKOUT")
        XCTAssertEqual(sentRequest["step"] as? String, "purchase")
        XCTAssertEqual(sentRequest["coupon"] as? String, "SAVE10")
        XCTAssertEqual(sentRequest["orderNo"] as? String, "ORDER-1")
    }

    func testPurchaseWithoutCouponSendsNoCouponKey() {
        let checkout = makeCheckout(orderNo: "ORDER-2", coupon: nil)

        let sentRequest = captureEvent {
            self.manager.sendPurchase(segmentifyObject: checkout) { _ in }
        }

        XCTAssertNil(sentRequest["coupon"])
        XCTAssertEqual(sentRequest["orderNo"] as? String, "ORDER-2")
    }

    func testPurchaseWithEmptyCouponSendsNoCouponKey() {
        let checkout = makeCheckout(orderNo: "ORDER-3", coupon: "")

        let sentRequest = captureEvent {
            self.manager.sendPurchase(segmentifyObject: checkout) { _ in }
        }

        XCTAssertNil(sentRequest["coupon"])
    }

    func testPurchaseAfterCouponPurchaseDoesNotRepeatCoupon() {
        let couponCheckout = makeCheckout(orderNo: "ORDER-4", coupon: "SAVE10")
        _ = captureEvent {
            self.manager.sendPurchase(segmentifyObject: couponCheckout) { _ in }
        }
        let plainCheckout = makeCheckout(orderNo: "ORDER-5", coupon: nil)

        let sentRequest = captureEvent {
            self.manager.sendPurchase(segmentifyObject: plainCheckout) { _ in }
        }

        XCTAssertNil(sentRequest["coupon"])
        XCTAssertEqual(sentRequest["orderNo"] as? String, "ORDER-5")
    }

    func testPaymentInformationAfterCouponPurchaseCarriesNoCoupon() {
        let couponCheckout = makeCheckout(orderNo: "ORDER-6", coupon: "SAVE10")
        _ = captureEvent {
            self.manager.sendPurchase(segmentifyObject: couponCheckout) { _ in }
        }
        let paymentCheckout = makeCheckout(orderNo: nil, coupon: "SAVE10")

        let sentRequest = captureEvent {
            self.manager.sendPaymentInformation(segmentifyObject: paymentCheckout) { _ in }
        }

        XCTAssertEqual(sentRequest["step"] as? String, "payment-info")
        XCTAssertNil(sentRequest["coupon"])
    }

    func testPurchaseWithoutOrderNoAfterOrderPurchaseSendsNoOrderNo() {
        _ = captureEvent {
            self.manager.sendPurchase(segmentifyObject: self.makeCheckout(orderNo: "ORDER-7", coupon: "SAVE10")) { _ in }
        }

        let sentRequest = captureEvent {
            self.manager.sendPurchase(segmentifyObject: self.makeCheckout(orderNo: nil, coupon: nil)) { _ in }
        }

        XCTAssertNil(sentRequest["orderNo"])
    }

    func testWhitespaceCouponSendsNoCouponKey() {
        let sentRequest = captureEvent {
            self.manager.sendPurchase(segmentifyObject: self.makeCheckout(orderNo: "ORDER-8", coupon: "  ")) { _ in }
        }

        XCTAssertNil(sentRequest["coupon"])
    }

    func testCouponIsTrimmed() {
        let sentRequest = captureEvent {
            self.manager.sendPurchase(segmentifyObject: self.makeCheckout(orderNo: "ORDER-9", coupon: " SAVE10 ")) { _ in }
        }

        XCTAssertEqual(sentRequest["coupon"] as? String, "SAVE10")
    }

    func testPurchaseWithoutModelCarriesCoupon() {
        let sentRequest = captureEvent {
            self.manager.sendPurchase(totalPrice: 100, productList: [["productId": "p1", "quantity": 1, "price": 100]], orderNo: "ORDER-10", coupon: "SAVE10", lang: nil, params: nil) { _ in }
        }

        XCTAssertEqual(sentRequest["coupon"] as? String, "SAVE10")
        XCTAssertEqual(sentRequest["orderNo"] as? String, "ORDER-10")
    }

    func testLegacyPurchaseAfterCouponPurchaseSendsNoCouponOrStaleOrderNo() {
        _ = captureEvent {
            self.manager.sendPurchase(segmentifyObject: self.makeCheckout(orderNo: "ORDER-11", coupon: "SAVE10")) { _ in }
        }

        let sentRequest = captureEvent {
            self.manager.sendPurchase(totalPrice: 100, productList: [["productId": "p1", "quantity": 1, "price": 100]], orderNo: nil, lang: nil, params: nil) { _ in }
        }

        XCTAssertNil(sentRequest["coupon"])
        XCTAssertNil(sentRequest["orderNo"])
    }

    private func makeCheckout(orderNo: String?, coupon: String?) -> CheckoutModel {
        let checkout = CheckoutModel()
        checkout.totalPrice = 100
        checkout.productList = [["productId": "p1", "quantity": 1, "price": 100]]
        checkout.orderNo = orderNo
        checkout.coupon = coupon
        return checkout
    }

    private func captureEvent(_ send: @escaping () -> Void) -> [AnyHashable: Any] {
        let eventSent = expectation(description: "checkout event dispatched")
        var sentRequest: [AnyHashable: Any] = [:]

        MockURLProtocol.requestHandler = stubAllRequests(onEvent: {
            sentRequest = self.manager.testingCurrentRequestDictionary()
            eventSent.fulfill()
        })

        send()

        wait(for: [eventSent], timeout: 3)
        return sentRequest
    }

    private func stubAllRequests(onEvent: @escaping () -> Void) -> (URLRequest) throws -> (HTTPURLResponse, Data) {
        { request in
            let path = request.url?.absoluteString ?? ""
            if path.contains("/add/events/") {
                onEvent()
            }
            let response = SegmentifyTestSupport.httpResponse(for: request)
            let data = try SegmentifyTestSupport.emptyEventResponse()
            return (response, data)
        }
    }

    // Every event starts with resetEventFields (SFY-28804): the fork's fields must
    // be in it, or a coupon or wishlist step would go out with the next event.
    func testStartingAnEventClearsTheCouponAndTheWishlistFields() {
        let request = SegmentifyRegisterRequest()
        request.coupon = "SAVE10"
        request.wishlistStep = "add"
        request.favoritesList = ["p1"]

        request.resetEventFields()

        XCTAssertNil(request.coupon)
        XCTAssertNil(request.wishlistStep)
        XCTAssertNil(request.favoritesList)
    }
}
