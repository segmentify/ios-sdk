import XCTest
@testable import DemoKit

/// Writes down what the push flow would send.
private final class FakePushEvents: PushEvents {
    var sent: [String] = []

    func register(token: String) {
        sent.append("PERMISSION_INFO \(token)")
    }

    func received(_ notice: PushNotice) {
        sent.append("VIEW \(notice.campaign ?? "nil")")
    }

    func clicked(_ notice: PushNotice, actionId: String?) {
        sent.append("CLICK \(notice.campaign ?? "nil")" + (actionId.map { " \($0)" } ?? ""))
    }
}

/// The push flow of the shared screen list: what is sent when, and which screen a tapped link opens.
final class PushTests: XCTestCase {
    private let events = FakePushEvents()
    private lazy var push = Push(events: events, knowsProduct: { $0 == "sku-1" })

    private func notification(_ link: String? = nil, buttons: [PushButton] = []) -> PushNotice {
        PushNotice(title: "Back in stock", message: "Your size is here", link: link, campaign: "push_1", buttons: buttons)
    }

    func testTheSubscriptionIsSentOnceThePermissionAndTheTokenAreBothThere() {
        push.tokenIs("token-1")
        XCTAssertEqual(events.sent, [], "a token alone sends nothing")

        push.permissionIs(granted: true)

        XCTAssertEqual(events.sent, ["PERMISSION_INFO token-1"])
        XCTAssertEqual(push.registeredToken, "token-1")
        XCTAssertEqual(push.permission, .granted)
    }

    func testTheOrderOfPermissionAndTokenDoesNotMatter() {
        push.permissionIs(granted: true)
        XCTAssertEqual(events.sent, [])

        push.tokenIs("token-1")

        XCTAssertEqual(events.sent, ["PERMISSION_INFO token-1"])
    }

    func testTheSameTokenIsNotSentTwiceAndANewOneIs() {
        push.permissionIs(granted: true)
        push.tokenIs("token-1")
        push.tokenIs("token-1")
        push.permissionIs(granted: true)

        push.tokenIs("token-2")

        XCTAssertEqual(events.sent, ["PERMISSION_INFO token-1", "PERMISSION_INFO token-2"])
    }

    func testWithoutPermissionNothingIsSent() {
        push.permissionIs(granted: false)
        push.tokenIs("token-1")

        XCTAssertEqual(events.sent, [])
        XCTAssertEqual(push.permission, .denied)
        XCTAssertNil(push.registeredToken)
        XCTAssertEqual(push.registerAgain(), "Allow notifications first.")
    }

    func testAnEmptyTokenIsNotAToken() {
        push.permissionIs(granted: true)

        push.tokenIs(" ")

        XCTAssertNil(push.token)
        XCTAssertEqual(push.registerAgain(), "The device has no token yet.")
        XCTAssertEqual(events.sent, [])
    }

    func testTheSubscriptionCanBeSentAgainForANewUser() {
        push.permissionIs(granted: true)
        push.tokenIs("token-1")
        events.sent.removeAll()

        push.clear()
        XCTAssertNil(push.registeredToken, "start over forgets that it was sent")
        XCTAssertNil(push.registerAgain())

        XCTAssertEqual(events.sent, ["PERMISSION_INFO token-1"])
        XCTAssertEqual(push.registeredToken, "token-1")
    }

    func testANotificationThatArrivesIsReportedAndKept() {
        let notice = notification()

        push.received(notice)

        XCTAssertEqual(events.sent, ["VIEW push_1"])
        XCTAssertEqual(push.last, notice)
        XCTAssertNil(push.open, "arriving opens nothing")
    }

    func testATappedNotificationIsReportedAndItsCategoryLinkIsOpened() {
        push.tapped(notification("velamarket://category/Home"))

        XCTAssertEqual(events.sent, ["CLICK push_1"])
        XCTAssertEqual(push.open, .category("Home"))
        XCTAssertNil(push.note)
    }

    func testALinkToAProductTheShopHasLoadedIsOpened() {
        push.tapped(notification("velamarket://product/sku-1"))

        XCTAssertEqual(push.open, .product("sku-1"))
    }

    func testALinkToAProductTheShopHasNotLoadedIsNotOpenedAndSaysWhy() {
        push.tapped(notification("velamarket://product/sku-9"))

        XCTAssertEqual(events.sent, ["CLICK push_1"], "the tap is reported all the same")
        XCTAssertNil(push.open)
        XCTAssertEqual(push.note, "The link names product sku-9, which the app has not loaded. The SDK cannot look a product up by its id.")
    }

    func testALinkTheAppDoesNotKnowIsNotOpenedAndSaysWhy() {
        push.tapped(notification("https://example.com/sale"))

        XCTAssertNil(push.open)
        XCTAssertEqual(push.note?.hasPrefix("Not a link this app can open: https://example.com/sale."), true)
    }

    func testANotificationWithoutALinkOpensNothingAndSaysNothing() {
        push.tapped(notification("velamarket://category/Home"))
        push.opened()

        push.tapped(notification(nil))

        XCTAssertNil(push.open)
        XCTAssertNil(push.note)
    }

    func testATappedButtonIsReportedWithItsIdAndItsOwnLinkIsOpened() {
        let buttons = [
            PushButton(actionId: "action0", title: "Shoes", link: "velamarket://category/Clothing"),
            PushButton(actionId: "action1", title: "Home", link: "velamarket://category/Home"),
        ]

        push.tapped(notification("velamarket://category/Accessories", buttons: buttons), actionId: "action1")

        XCTAssertEqual(events.sent, ["CLICK push_1 action1"])
        XCTAssertEqual(push.open, .category("Home"))
    }

    func testATapThatIsNotOnAButtonOpensTheNotificationsOwnLink() {
        let buttons = [PushButton(actionId: "action0", title: "Shoes", link: "velamarket://category/Clothing")]

        push.tapped(notification("velamarket://category/Accessories", buttons: buttons), actionId: "com.apple.UNNotificationDefaultActionIdentifier")

        XCTAssertEqual(push.open, .category("Accessories"))
    }

    func testTheTestLinkOpensAScreenWithoutSendingAnything() {
        push.follow("velamarket://category/Home")

        XCTAssertEqual(push.open, .category("Home"))
        XCTAssertEqual(events.sent, [])

        push.opened()
        XCTAssertNil(push.open)
    }

    func testLinksAreReadLeniently() {
        XCTAssertEqual(linkTarget(" VelaMarket://product/sku-1 "), .product("sku-1"))
        XCTAssertEqual(linkTarget("velamarket://category/Home%20Decor/?utm=x"), .category("Home Decor"))
        XCTAssertNil(linkTarget("velamarket://product/"))
        XCTAssertNil(linkTarget("velamarket://basket/1"))
        XCTAssertNil(linkTarget("myapp://product/1"))
        XCTAssertNil(linkTarget(nil))
    }
}
