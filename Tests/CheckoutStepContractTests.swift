import XCTest
@testable import Segmentify

/// SFY-29151: checkout steps the backend (commons CheckoutStepValue) knows.
/// Any other value makes gandalf reject the whole call with NO_EVENT.
final class CheckoutStepContractTests: XCTestCase {
    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var checkoutSteps: [String] = []

    private let backendSteps: Set<String> = ["view-basket", "customer-info", "payment-info", "purchase", "offline-purchase"]

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        MockURLProtocol.requestHandler = SegmentifyTestSupport.routeRequests { [unowned self] request in
            if SegmentifyTestSupport.eventName(of: request) == "CHECKOUT",
               let step = SegmentifyTestSupport.requestBody(of: request)?["step"] as? String {
                self.lock.lock()
                self.checkoutSteps.append(step)
                self.lock.unlock()
            }
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["statusCode": "SUCCESS", "responses": [[]]]))
        }
    }

    override func tearDown() {
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyTestSupport.resetTestNetworking()
        super.tearDown()
    }

    private func sentSteps() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return checkoutSteps
    }

    func testEveryCheckoutStepTheSdkSendsIsOneTheBackendKnows() {
        let sent: Set<String> = [
            SegmentifyManager.viewBasketStep,
            SegmentifyManager.customerInformationStep,
            SegmentifyManager.paymentInformationStep,
            SegmentifyManager.paymentPurchaseStep
        ]

        XCTAssertTrue(sent.isSubset(of: backendSteps), "unknown to the backend: \(sent.subtracting(backendSteps))")
    }

    func testCustomerInformationIsSentAsCustomerInfo() {
        let answered = expectation(description: "the checkout answer")
        manager.sendCustomerInformation(totalPrice: 10, productList: [["productId": "p1", "price": 10, "quantity": 1]], lang: nil, params: nil) { _ in
            answered.fulfill()
        }
        wait(for: [answered], timeout: 15)

        XCTAssertEqual(sentSteps(), ["customer-info"])
    }
}
