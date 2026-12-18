import XCTest
@testable import Segmentify

/// SFY-28804: two things an app could not do. See the SDK's HTTP requests
/// (for a request log in a test build), and make the SDK forget its user.
/// The same two additions as in the Android SDK (SFY-28805).
final class RequestObserverAndResetTests: XCTestCase {
    private enum Answer {
        case status(Int)
        case noConnection
    }

    private var manager: SegmentifyManager!
    private let lock = NSLock()
    private var script: [Answer] = []
    private var keyRequests = 0
    private var eventBodies: [[String: Any]] = []
    private var records: [SegmentifyRequestRecord] = []

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        manager.testingClearNetworkSession()
        SegmentifyManager.setPushConfig(dataCenterUrlPush: SegmentifyTestSupport.dataCenterURL)
        SegmentifyManager.sessionRetryDelays = [0.01, 0.01]
        script = []
        keyRequests = 0
        eventBodies = []
        records = []
        MockURLProtocol.requestHandler = { [unowned self] request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/get/key") {
                // A new user and session for every key request.
                self.lock.lock()
                self.keyRequests += 1
                let n = self.keyRequests
                self.lock.unlock()
                let keys = url.contains("count=2") ? ["user-\(n)", "session-\(n)"] : ["session-\(n)"]
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(keys))
            }
            let success = try SegmentifyTestSupport.jsonData(["statusCode": "SUCCESS", "responses": [[]] as [[Any]]])
            guard let body = SegmentifyTestSupport.requestBody(of: request), body["name"] as? String == "PAGE_VIEW" else {
                return (SegmentifyTestSupport.httpResponse(for: request), success)
            }
            self.lock.lock()
            self.eventBodies.append(body)
            let answer = self.script.isEmpty ? Answer.status(200) : self.script.removeFirst()
            self.lock.unlock()
            switch answer {
            case .noConnection:
                throw URLError(.notConnectedToInternet)
            case .status(let status):
                let failure = try SegmentifyTestSupport.jsonData(["error": "down"])
                return (SegmentifyTestSupport.httpResponse(for: request, statusCode: status), status == 200 ? success : failure)
            }
        }
        SegmentifyManager.setRequestObserver { [unowned self] record in
            self.lock.lock()
            self.records.append(record)
            self.lock.unlock()
        }
    }

    override func tearDown() {
        SegmentifyManager.setRequestObserver(nil)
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

    private func allRecords() -> [SegmentifyRequestRecord] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }

    /// The records of the page view for `category`.
    private func events(_ category: String) -> [SegmentifyRequestRecord] {
        allRecords().filter { $0.url.contains("/add/events") && ($0.requestBody ?? "").contains("\"\(category)\"") }
    }

    /// Sends a page view and waits until the app has heard back.
    private func pageView(_ category: String, answeredWith answers: [Answer] = []) {
        lock.lock()
        script = answers
        lock.unlock()
        var answered = false
        let page = PageModel()
        page.category = category
        manager.sendPageView(segmentifyObject: page, callback: { _ in answered = true }, onError: { _ in answered = true })
        waitUntil("an answer to the page view \(category)") { answered }
    }

    private func sentBody(_ category: String) -> [String: Any]? {
        lock.lock()
        defer { lock.unlock() }
        return eventBodies.first { $0["category"] as? String == category }
    }

    // MARK: The observer

    func testClaimTokensInAnEventsAnswerReachTheObserverMaskedAndTheSdkGetsThemAsTheyCame() {
        let answer = Data(#"{"campaigns":[[{"instanceId":"wof-1","claimToken":"secret-token-1"}]]}"#.utf8)
        var request = URLRequest(url: URL(string: "\(SegmentifyTestSupport.dataCenterURL)/add/events/v1.json?apiKey=k")!)
        request.httpMethod = "POST"
        request.httpBody = Data(#"{"name":"PAGE_VIEW"}"#.utf8)
        var received: Data?

        let completion = SegmentifyRequestObservation.observing(request) { data, _, _ in received = data }
        completion(answer, SegmentifyTestSupport.httpResponse(for: request), nil)

        XCTAssertEqual(received, answer)
        guard let observed = allRecords().last(where: { $0.url.contains("apiKey=k") })?.responseBody else {
            return XCTFail("no record")
        }
        XCTAssertFalse(observed.contains("secret"), observed)
        XCTAssertTrue(observed.contains(#""instanceId":"wof-1""#), observed)
        XCTAssertTrue(observed.contains(#""claimToken":"<redacted>""#), observed)
    }

    func testAClaimTokenCutOffAtTheEndOfAnObservedBodyIsMaskedToo() {
        XCTAssertEqual(SegmentifyLog.redactingClaimTokens(in: #"{"a":1,"claimToken":"secret-tok"#), #"{"a":1,"claimToken":"<redacted>""#)
        XCTAssertFalse(SegmentifyLog.redactingClaimTokens(in: #"{"claimToken":"secret\"#).contains("secret"))
        XCTAssertEqual(SegmentifyLog.redactingClaimTokens(in: #"{"claimToken":null}"#), #"{"claimToken":null}"#)
    }

    func testAnEventIsReportedWithWhatWasSentAndWhatCameBack() {
        pageView("Observed Page")

        waitUntil("the event's record") { self.events("Observed Page").count == 1 }
        guard let record = events("Observed Page").first else {
            return XCTFail("no record")
        }
        XCTAssertEqual(record.method, "POST")
        XCTAssertTrue(record.url.contains("apiKey="), record.url)
        XCTAssertEqual(record.httpStatus, 200)
        XCTAssertTrue((record.responseBody ?? "").contains("SUCCESS"), record.responseBody ?? "nil")
        XCTAssertNil(record.error)
        XCTAssertGreaterThanOrEqual(record.durationMillis, 0)
    }

    func testEveryAttemptOfAnEventThatIsSentAgainIsReported() {
        pageView("Retried Page", answeredWith: [.status(500), .status(503)])

        waitUntil("three records") { self.events("Retried Page").count == 3 }
        XCTAssertEqual(events("Retried Page").map { $0.httpStatus }, [500, 503, 200])
        XCTAssertTrue((events("Retried Page").first?.responseBody ?? "").contains("down"))
    }

    func testARequestThatGotNoAnswerIsReportedWithItsError() {
        pageView("Dropped Page", answeredWith: [.noConnection])

        waitUntil("two records") { self.events("Dropped Page").count == 2 }
        guard let dropped = events("Dropped Page").first else {
            return XCTFail("no record")
        }
        XCTAssertNil(dropped.httpStatus)
        XCTAssertNil(dropped.responseBody)
        XCTAssertNotNil(dropped.error)
        XCTAssertEqual(events("Dropped Page").last?.httpStatus, 200)
    }

    func testTheKeyRequestIsReportedToo() {
        pageView("With Key")

        waitUntil("the key request's record") { self.allRecords().contains { $0.url.contains("/get/key") } }
        let key = allRecords().first { $0.url.contains("/get/key") }
        XCTAssertEqual(key?.method, "GET")
        XCTAssertNil(key?.requestBody)
        XCTAssertEqual(key?.httpStatus, 200)
    }

    func testAPushSubscriptionIsReportedToo() {
        let notification = NotificationModel()
        notification.type = .PERMISSION_INFO
        notification.deviceToken = "device-token"

        manager.sendNotification(segmentifyObject: notification)

        waitUntil("the subscription's record") { self.allRecords().contains { $0.url.contains("/native/subscription/push") } }
        let record = allRecords().first { $0.url.contains("/native/subscription/push") }
        XCTAssertEqual(record?.method, "POST")
        XCTAssertTrue((record?.requestBody ?? "").contains("device-token"))
    }

    func testARemovedObserverHearsNothingMore() {
        pageView("Before Removal")
        waitUntil("the first record") { self.events("Before Removal").count == 1 }

        SegmentifyManager.setRequestObserver(nil)
        pageView("After Removal")
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))

        XCTAssertTrue(events("After Removal").isEmpty)
    }

    // MARK: Reset

    func testAfterAResetTheNextEventBelongsToANewUser() {
        pageView("First User")
        let first = sentBody("First User")
        XCTAssertNotNil(first?["userId"] as? String)

        SegmentifyManager.resetIdentity()
        pageView("Second User")

        // Which key request served which user depends on timing; what counts
        // is that both ids are new and are the ones now stored.
        let second = sentBody("Second User")
        XCTAssertNotNil(second?["userId"] as? String)
        XCTAssertNotEqual(second?["userId"] as? String, first?["userId"] as? String)
        XCTAssertNotEqual(second?["sessionId"] as? String, first?["sessionId"] as? String)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "SEGMENTIFY_USER_ID"), second?["userId"] as? String)
    }

    func testAResetDropsAnIdLeftByAnOlderSdkVersion() {
        // Older versions stored an app-provided id under this key; current
        // ones only read it, so nothing else can remove it.
        UserDefaults.standard.set("legacy-user", forKey: "UserSentUserId")

        SegmentifyManager.resetIdentity()
        pageView("After Legacy")

        XCTAssertNil(UserDefaults.standard.object(forKey: "UserSentUserId"))
        let userId = sentBody("After Legacy")?["userId"] as? String
        XCTAssertNotNil(userId)
        XCTAssertNotEqual(userId, "legacy-user")
    }

    func testAResetForgetsTheBannersTheUserClicked() {
        let banner = BannerOperationsModel()
        banner.title = "Sale"
        banner.group = "hero"
        banner.order = 1
        manager.sendBannerClickEvent(segmentifyObject: banner)
        XCTAssertEqual(manager.testingClickedBannerCount, 1)

        SegmentifyManager.resetIdentity()

        XCTAssertEqual(manager.testingClickedBannerCount, 0)
    }
}
