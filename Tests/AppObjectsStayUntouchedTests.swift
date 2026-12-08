import XCTest
@testable import Segmentify

/// SFY-28804: the SDK does not write into an object the app hands over, and
/// what it sends is what the object held when the app sent it. Same rule as
/// the Android SDK (SFY-28805).
final class AppObjectsStayUntouchedTests: XCTestCase {
    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var requests: [(url: String, body: [String: Any])] = []

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        manager.testingClearNetworkSession()
        SegmentifyManager.setPushConfig(dataCenterUrlPush: SegmentifyTestSupport.dataCenterURL)
        SegmentifyManager.sessionRetryDelays = [0.01, 0.01]
        requests = []
        MockURLProtocol.requestHandler = { [unowned self] request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/get/key") {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            let body = SegmentifyTestSupport.requestBody(of: request) ?? [:]
            self.lock.lock()
            self.requests.append((url, body))
            self.lock.unlock()
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["statusCode": "SUCCESS", "responses": [[]] as [[Any]]]))
        }
    }

    override func tearDown() {
        waitUntil("the session request to finish") { self.manager.testingIsSessionRequestIdle }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyManager.sessionRetryDelays = SegmentifyManager.defaultSessionRetryDelays
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyTestSupport.clearSessionDefaults()
        super.tearDown()
    }

    // MARK: Helpers

    /// The banner events sent for the banner titled `title`, once there are `count` of them.
    private func bannerEvents(titled title: String, count: Int) -> [[String: Any]] {
        func find() -> [[String: Any]] {
            lock.lock()
            defer { lock.unlock() }
            return requests.map { $0.body }.filter { $0["name"] as? String == "BANNER_OPERATIONS" && $0["title"] as? String == title }
        }
        waitUntil("\(count) banner event(s) for \(title)") { find().count >= count }
        return find()
    }

    private func subscription() -> [String: Any] {
        func find() -> [String: Any]? {
            lock.lock()
            defer { lock.unlock() }
            return requests.first { $0.url.contains("/native/subscription/push") }?.body
        }
        waitUntil("the subscription request") { find() != nil }
        return find() ?? [:]
    }

    private func makeBanner(_ title: String) -> BannerOperationsModel {
        let banner = BannerOperationsModel()
        banner.title = title
        banner.group = "hero"
        banner.order = 1
        return banner
    }

    // MARK: Banner events

    func testOneBannerObjectUsedForAnImpressionAndThenAClickSendsAClick() {
        let banner = makeBanner("Reused")

        manager.sendBannerImpressionEvent(segmentifyObject: banner)
        _ = bannerEvents(titled: "Reused", count: 1)
        manager.sendBannerClickEvent(segmentifyObject: banner)

        let types = bannerEvents(titled: "Reused", count: 2).map { $0["type"] as? String }
        XCTAssertEqual(types, ["impression", "click"])
    }

    func testBannerEventsLeaveTheAppsObjectAsItWas() {
        let impression = makeBanner("Impression")
        let click = makeBanner("Click")
        let update = makeBanner("Update")

        manager.sendBannerImpressionEvent(segmentifyObject: impression)
        manager.sendBannerClickEvent(segmentifyObject: click)
        manager.sendBannerUpdateEvent(segmentifyObject: update)

        XCTAssertEqual(bannerEvents(titled: "Impression", count: 1).first?["type"] as? String, "impression")
        XCTAssertEqual(bannerEvents(titled: "Click", count: 1).first?["type"] as? String, "click")
        XCTAssertEqual(bannerEvents(titled: "Update", count: 1).first?["type"] as? String, "update")
        XCTAssertNil(impression.type)
        XCTAssertNil(click.type)
        XCTAssertNil(update.type)
    }

    /// Unchanged behaviour: a type the app sets itself is the one that is sent.
    func testATypeTheAppSetOnItsBannerIsSent() {
        let banner = makeBanner("Own Type")
        banner.type = "own-type"

        manager.sendBannerImpressionEvent(segmentifyObject: banner)

        XCTAssertEqual(bannerEvents(titled: "Own Type", count: 1).first?["type"] as? String, "own-type")
    }

    // MARK: Push subscription

    private func makeNotification() -> NotificationModel {
        let notification = NotificationModel()
        notification.type = .PERMISSION_INFO
        notification.deviceToken = "device-token"
        return notification
    }

    func testTheSubscriptionLeavesTheAppsObjectAsItWas() {
        let notification = makeNotification()
        XCTAssertNil(notification.userId, "first launch: no user id is known yet")

        manager.sendNotification(segmentifyObject: notification)

        XCTAssertEqual(subscription()["userId"] as? String, "user-1")
        XCTAssertNil(notification.userId, "the user id was written into the app's object")
    }

    func testASubscriptionThatWaitedForTheUserIdCarriesWhatItHeldWhenTheAppSentIt() {
        let notification = makeNotification()

        manager.sendNotification(segmentifyObject: notification)
        // The app reuses its object while the SDK is still fetching the user id.
        notification.deviceToken = "another-token"

        XCTAssertEqual(subscription()["deviceToken"] as? String, "device-token")
    }

    func testASubscriptionWithAKnownUserIdIsSentWithIt() {
        UserDefaults.standard.set("stored-user", forKey: "SEGMENTIFY_USER_ID")
        let notification = makeNotification()
        notification.userId = nil

        manager.sendNotification(segmentifyObject: notification)

        XCTAssertEqual(subscription()["userId"] as? String, "stored-user")
        XCTAssertNil(notification.userId)
    }
}
