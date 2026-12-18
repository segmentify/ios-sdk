import XCTest
@testable import Segmentify

/// SFY-28780: the push subscription carries the user id, also on first launch.
final class PushSubscriptionTests: XCTestCase {
    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var requests: [(url: String, body: [String: Any])] = []
    private var keyStatus = 200

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        manager.testingClearNetworkSession()
        SegmentifyManager.setPushConfig(dataCenterUrlPush: SegmentifyTestSupport.dataCenterURL)
        SegmentifyManager.sessionRetryDelays = [0.01, 0.01]
        MockURLProtocol.requestHandler = { [unowned self] request in
            let url = request.url?.absoluteString ?? ""
            let body = SegmentifyTestSupport.requestBody(of: request) ?? [:]
            self.lock.lock()
            self.requests.append((url, body))
            self.lock.unlock()
            if url.contains("/get/key") {
                if self.keyStatus != 200 {
                    return (SegmentifyTestSupport.httpResponse(for: request, statusCode: self.keyStatus), Data())
                }
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            return (SegmentifyTestSupport.httpResponse(for: request), Data("{}".utf8))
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

    private func recorded() -> [(url: String, body: [String: Any])] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    private func subscribe() {
        let notification = NotificationModel()
        notification.type = .PERMISSION_INFO
        notification.deviceToken = "device-token"
        manager.sendNotification(segmentifyObject: notification)
        waitUntil("the subscription request") {
            self.recorded().contains { $0.url.contains("/native/subscription/push") }
        }
    }

    // SFY-24754: what gimli stores for push buttons, as the server receives it.
    func testRegistrationCarriesSupportsActionsOnlyAfterEnablePushActions() {
        defer { SegmentifyManager.pushActionsEnabled = nil }
        SegmentifyManager.pushActionsEnabled = nil
        subscribe()
        let without = recorded().last { $0.url.contains("/native/subscription/push") }
        XCTAssertNil(without?.body["supportsActions"], "\(without?.body ?? [:])")

        SegmentifyManager.enablePushActions()
        lock.lock(); requests.removeAll(); lock.unlock()
        subscribe()
        let with = recorded().last { $0.url.contains("/native/subscription/push") }
        XCTAssertEqual(with?.body["supportsActions"] as? Bool, true, "\(with?.body ?? [:])")
    }

    func testFirstLaunchSubscriptionWaitsForTheUserId() {
        subscribe()

        let urls = recorded().map(\.url)
        let keyIndex = urls.firstIndex { $0.contains("/get/key") }
        let pushIndex = urls.firstIndex { $0.contains("/native/subscription/push") }
        XCTAssertNotNil(keyIndex, "\(urls)")
        if let keyIndex, let pushIndex {
            XCTAssertLessThan(keyIndex, pushIndex, "the subscription went out before the user id arrived: \(urls)")
        }
        let push = recorded().first { $0.url.contains("/native/subscription/push") }
        XCTAssertEqual(push?.body["userId"] as? String, "user-1", "\(push?.body ?? [:])")
    }

    func testSubscriptionIsStillSentWhenNoUserIdCanBeObtained() {
        keyStatus = 500

        subscribe()

        let push = recorded().first { $0.url.contains("/native/subscription/push") }
        XCTAssertNotNil(push)
        XCTAssertEqual(push?.body["deviceToken"] as? String, "device-token")
    }
}
