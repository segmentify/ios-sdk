import UIKit
import XCTest
@testable import Segmentify

/// SFY-28188: the coupon campaigns of an event response reach the app, and the
/// app claims a coupon with the campaign's claim token. The same contract as
/// in the Android and React Native SDKs.
final class ClaimCouponTests: XCTestCase {
    private enum Answer {
        case json(Any)
        case status(Int)
        case garbage
        case noConnection
    }

    private var manager: SegmentifyManager!
    private let lock = NSLock()
    /// Answers for the coupon endpoints, in the order the requests arrive.
    private var script: [Answer] = []
    private var couponRequests: [URLRequest] = []
    private var couponBodies: [[String: Any]] = []
    private var eventAnswer: [String: Any] = ["statusCode": "SUCCESS", "responses": [[]] as [[Any]]]
    private var lines: [String] = []
    private var records: [SegmentifyRequestRecord] = []
    private var originalSink: ((String) -> Void)!

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        script = []
        couponRequests = []
        couponBodies = []
        lines = []
        records = []
        originalSink = SegmentifyLog.sink
        SegmentifyLog.sink = { [unowned self] line in
            self.lock.lock()
            self.lines.append(line)
            self.lock.unlock()
        }
        MockURLProtocol.requestHandler = { [unowned self] request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/get/key") {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            guard url.contains("/coupon/") else {
                self.lock.lock()
                let answer = self.eventAnswer
                self.lock.unlock()
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(answer))
            }
            self.lock.lock()
            self.couponRequests.append(request)
            self.couponBodies.append(SegmentifyTestSupport.requestBody(of: request) ?? [:])
            let answer = self.script.isEmpty ? Answer.status(500) : self.script.removeFirst()
            self.lock.unlock()
            switch answer {
            case .json(let object):
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(object))
            case .status(let status):
                return (SegmentifyTestSupport.httpResponse(for: request, statusCode: status), Data("{\"error\":\"down\"}".utf8))
            case .garbage:
                return (SegmentifyTestSupport.httpResponse(for: request), Data("<html>not json</html>".utf8))
            case .noConnection:
                throw URLError(.notConnectedToInternet)
            }
        }
    }

    override func tearDown() {
        SegmentifyManager.sharedManager().couponCampaignHandler = nil
        SegmentifyManager.setRequestObserver(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        SegmentifyLog.sink = originalSink
        _ = SegmentifyManager.logStatus(isVisible: false)
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyTestSupport.clearSessionDefaults()
        super.tearDown()
    }

    // MARK: Helpers

    private func answer(_ answers: Answer...) {
        lock.lock()
        script = answers
        lock.unlock()
    }

    private var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return couponRequests
    }

    private var bodies: [[String: Any]] {
        lock.lock()
        defer { lock.unlock() }
        return couponBodies
    }

    private var loggedLines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }

    private func path(of request: URLRequest) -> String {
        request.url?.path ?? ""
    }

    /// Claims and waits for the answer; fails unless it comes exactly once,
    /// on the main queue.
    private func claim(token: String = "token-1", instanceId: String = "inst-1") -> ClaimCouponResult {
        var results: [ClaimCouponResult] = []
        var onMain = true
        manager.claimCoupon(token: token, instanceId: instanceId) { result in
            onMain = onMain && Thread.isMainThread
            results.append(result)
        }
        waitUntil("the claim's answer") { !results.isEmpty }
        // A second answer, or a late request, would arrive now.
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        XCTAssertEqual(results.count, 1, "answered \(results.count) times")
        XCTAssertTrue(onMain, "not answered on the main queue")
        return results.first ?? ClaimCouponResult(result: "none")
    }

    // MARK: The request

    func testAClaimIsOnePostToTheClaimEndpointWithTheTokenAndTheIds() {
        answer(.json(["result": "LOSE"]))

        _ = claim(token: "token-1", instanceId: "inst-1")

        XCTAssertEqual(requests.count, 1)
        guard let request = requests.first else {
            return
        }
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(path(of: request), "/coupon/claim/v1.json")
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "apiKey" }?.value, SegmentifyTestSupport.apiKey)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), SegmentifyTestSupport.subDomain)
        XCTAssertTrue((request.value(forHTTPHeaderField: "User-Agent") ?? "").hasPrefix("SegmentifySDK/"), request.value(forHTTPHeaderField: "User-Agent") ?? "nil")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let body = bodies.first ?? [:]
        XCTAssertEqual(body["token"] as? String, "token-1")
        XCTAssertEqual(body["userId"] as? String, "test-user")
        XCTAssertEqual(body["sessionId"] as? String, "test-session")
        XCTAssertEqual(body.count, 3, "only token, userId and sessionId are sent: \(body.keys)")
    }

    func testWithoutASessionNothingIsSentAndTheAnswerIsUnavailable() {
        manager.testingClearNetworkSession()
        SegmentifyTestSupport.clearSessionDefaults()
        answer(.json(["result": "WIN", "code": "CODE"]))

        let result = claim()

        XCTAssertEqual(result.result, ClaimCouponResult.unavailable)
        XCTAssertTrue(requests.isEmpty)
    }

    func testWithoutConfigurationNothingIsSentAndTheAnswerIsUnavailable() {
        SegmentifyManager.testingUnconfigure()
        manager = SegmentifyManager.sharedManager()
        answer(.json(["result": "WIN", "code": "CODE"]))

        let result = claim()

        XCTAssertEqual(result.result, ClaimCouponResult.unavailable)
        XCTAssertTrue(requests.isEmpty)
    }

    /// The subdomain is the claim's Origin; gandalf refuses a claim from any
    /// other origin (WRONG_ORIGIN), so without one there is nothing to ask.
    func testWithoutASubdomainNothingIsSentAndTheAnswerIsUnavailable() {
        for blank in ["", "  "] {
            SegmentifyManager.config(appkey: SegmentifyTestSupport.apiKey, dataCenterUrl: SegmentifyTestSupport.dataCenterURL, subDomain: blank)
            answer(.json(["result": "WIN", "code": "CODE"]))

            let result = claim()

            XCTAssertEqual(result.result, ClaimCouponResult.unavailable, "subdomain '\(blank)'")
            XCTAssertTrue(requests.isEmpty, "subdomain '\(blank)': \(requests.map(path(of:)))")
        }
    }

    func testABlankTokenIsNotSent() {
        answer(.json(["result": "WIN", "code": "CODE"]))

        let result = claim(token: "  ")

        XCTAssertEqual(result.result, ClaimCouponResult.unavailable)
        XCTAssertTrue(requests.isEmpty)
    }

    // MARK: The answer

    func testAWinCarriesEveryField() {
        answer(.json([
            "result": "WIN",
            "sliceId": "slice-3",
            "code": "SAVE20",
            "couponUrl": "https://example.com/coupon",
            "description": "20% off",
            "expiresAt": 1_767_225_599_000 as Int64
        ] as [String: Any]))

        let result = claim()

        XCTAssertEqual(result, ClaimCouponResult(
            result: ClaimCouponResult.win,
            sliceId: "slice-3",
            code: "SAVE20",
            couponUrl: "https://example.com/coupon",
            description: "20% off",
            expiresAt: 1_767_225_599_000
        ))
        XCTAssertNil(result.fallbackText)
    }

    func testALoseHasNoCouponAndNoFallbackText() {
        answer(.json(["result": "LOSE"]))

        let result = claim()

        XCTAssertEqual(result, ClaimCouponResult(result: ClaimCouponResult.lose))
        XCTAssertNil(result.fallbackText)
    }

    func testUnavailableHasTheFallbackText() {
        answer(.json(["result": "UNAVAILABLE"]))

        let result = claim()

        XCTAssertEqual(result, ClaimCouponResult(result: ClaimCouponResult.unavailable))
        XCTAssertEqual(result.fallbackText, "Offer not available")
        XCTAssertEqual(requests.count, 1)
    }

    func testNoConnectionIsUnavailable() {
        answer(.noConnection)

        XCTAssertEqual(claim().result, ClaimCouponResult.unavailable)
        XCTAssertEqual(requests.count, 1, "a claim is not retried")
    }

    func testAServerErrorIsUnavailable() {
        answer(.status(500))

        XCTAssertEqual(claim().result, ClaimCouponResult.unavailable)
        XCTAssertEqual(requests.count, 1, "a claim is not retried")
    }

    func testABodyThatIsNotJsonIsUnavailable() {
        answer(.garbage)

        XCTAssertEqual(claim().result, ClaimCouponResult.unavailable)
    }

    func testAnUnknownResultIsUnavailable() {
        answer(.json(["result": "MAYBE", "code": "CODE"]))

        let result = claim()

        XCTAssertEqual(result, ClaimCouponResult(result: ClaimCouponResult.unavailable))
    }

    func testTheFallbackTextBelongsToUnavailableOnly() {
        XCTAssertEqual(ClaimCouponResult.offerNotAvailableText, "Offer not available")
        XCTAssertEqual(ClaimCouponResult(result: ClaimCouponResult.unavailable).fallbackText, ClaimCouponResult.offerNotAvailableText)
        XCTAssertNil(ClaimCouponResult(result: ClaimCouponResult.win, code: "CODE").fallbackText)
        XCTAssertNil(ClaimCouponResult(result: ClaimCouponResult.lose).fallbackText)
        XCTAssertEqual([ClaimCouponResult.win, ClaimCouponResult.lose, ClaimCouponResult.unavailable], ["WIN", "LOSE", "UNAVAILABLE"])
    }

    // MARK: An expired token

    func testAnExpiredTokenIsRefreshedOnceAndTheClaimMadeWithTheNewOne() {
        answer(
            .json(["result": "UNAVAILABLE", "reason": "TOKEN_EXPIRED"]),
            .json(["result": "TOKEN", "claimToken": "token-2"]),
            .json(["result": "WIN", "code": "SAVE20"])
        )

        let result = claim(token: "token-1")

        XCTAssertEqual(result.result, ClaimCouponResult.win)
        XCTAssertEqual(result.code, "SAVE20")
        XCTAssertEqual(requests.map(path(of:)), ["/coupon/claim/v1.json", "/coupon/claim-token/v1.json", "/coupon/claim/v1.json"])
        XCTAssertEqual(bodies.map { $0["token"] as? String }, ["token-1", "token-1", "token-2"])
        let refresh = requests[1]
        XCTAssertEqual(refresh.value(forHTTPHeaderField: "Origin"), SegmentifyTestSupport.subDomain)
        XCTAssertTrue((refresh.value(forHTTPHeaderField: "User-Agent") ?? "").hasPrefix("SegmentifySDK/"))
        XCTAssertEqual(bodies[1]["userId"] as? String, "test-user")
        XCTAssertEqual(bodies[1]["sessionId"] as? String, "test-session")
    }

    func testASecondExpiredTokenIsUnavailableAfterThreeRequests() {
        answer(
            .json(["result": "UNAVAILABLE", "reason": "TOKEN_EXPIRED"]),
            .json(["result": "TOKEN", "claimToken": "token-2"]),
            .json(["result": "UNAVAILABLE", "reason": "TOKEN_EXPIRED"]),
            .json(["result": "TOKEN", "claimToken": "token-3"]),
            .json(["result": "WIN", "code": "SAVE20"])
        )

        let result = claim()

        XCTAssertEqual(result, ClaimCouponResult(result: ClaimCouponResult.unavailable))
        XCTAssertEqual(requests.count, 3, "never a second refresh")
    }

    func testARefusedRefreshIsUnavailable() {
        answer(
            .json(["result": "UNAVAILABLE", "reason": "TOKEN_EXPIRED"]),
            .json(["result": "UNAVAILABLE"])
        )

        XCTAssertEqual(claim().result, ClaimCouponResult.unavailable)
        XCTAssertEqual(requests.count, 2)
    }

    func testAFailedRefreshIsUnavailable() {
        answer(
            .json(["result": "UNAVAILABLE", "reason": "TOKEN_EXPIRED"]),
            .status(500)
        )

        XCTAssertEqual(claim().result, ClaimCouponResult.unavailable)
        XCTAssertEqual(requests.count, 2)
    }

    // MARK: Privacy

    func testNeitherTheTokenNorTheCodeIsLogged() {
        _ = SegmentifyManager.logStatus(isVisible: true)
        answer(
            .json(["result": "UNAVAILABLE", "reason": "TOKEN_EXPIRED"]),
            .json(["result": "TOKEN", "claimToken": "secret-token-2"]),
            .json(["result": "WIN", "code": "SECRET-CODE", "couponUrl": "https://example.com/c/SECRET-CODE"])
        )

        let result = claim(token: "secret-token-1", instanceId: "inst-logged")

        XCTAssertEqual(result.code, "SECRET-CODE")
        let logged = loggedLines
        XCTAssertFalse(logged.isEmpty, "logging is on, the claim should say what it does")
        XCTAssertTrue(logged.contains { $0.contains("inst-logged") }, "\(logged)")
        for secret in ["secret-token-1", "secret-token-2", "SECRET-CODE", "test-user", "test-session"] {
            XCTAssertFalse(logged.contains { $0.contains(secret) }, "\(secret) was logged: \(logged)")
        }
    }

    func testTheRequestObserverDoesNotSeeTheClaimBodies() {
        SegmentifyManager.setRequestObserver { [unowned self] record in
            self.lock.lock()
            self.records.append(record)
            self.lock.unlock()
        }
        answer(.json(["result": "WIN", "code": "SECRET-CODE"]))

        _ = claim(token: "secret-token-1")

        waitUntil("the claim's record") {
            self.lock.lock()
            defer { self.lock.unlock() }
            return self.records.contains { $0.url.contains("/coupon/claim/v1.json") }
        }
        lock.lock()
        let record = records.first { $0.url.contains("/coupon/claim/v1.json") }
        lock.unlock()
        XCTAssertEqual(record?.method, "POST")
        XCTAssertEqual(record?.httpStatus, 200)
        XCTAssertNil(record?.requestBody)
        XCTAssertNil(record?.responseBody)
    }

    /// Printing a campaign or a result, as an app might in a log line, shows
    /// neither the claim token nor the coupon code.
    func testPrintingACampaignDoesNotShowItsClaimToken() {
        let campaign = CouponCampaign(instanceId: "inst-1", type: "POP_UP_BANNER_WHEEL", claimToken: "secret-token-1")
        var dumped = ""
        dump(campaign, to: &dumped)

        let printed = [String(describing: campaign), String(reflecting: campaign), "\(campaign)", "\([campaign])", dumped]

        XCTAssertEqual(String(describing: campaign), "CouponCampaign(instanceId=inst-1, type=POP_UP_BANNER_WHEEL, claimToken=<redacted>)")
        for text in printed {
            XCTAssertFalse(text.contains("secret-token-1"), text)
            XCTAssertTrue(text.contains("inst-1"), text)
        }
    }

    func testPrintingAResultDoesNotShowTheCode() {
        let result = ClaimCouponResult(
            result: ClaimCouponResult.win,
            sliceId: "slice-3",
            code: "SECRET-CODE",
            couponUrl: "https://example.com/c/SECRET-CODE",
            description: "20% off",
            expiresAt: 1_767_225_599_000
        )
        var dumped = ""
        dump(result, to: &dumped)

        let printed = [String(describing: result), String(reflecting: result), "\(result)", "\([result])", dumped]

        XCTAssertEqual(String(describing: result), "ClaimCouponResult(result=WIN, sliceId=slice-3, expiresAt=1767225599000)")
        for text in printed {
            XCTAssertFalse(text.contains("SECRET-CODE"), text)
            XCTAssertTrue(text.contains("WIN"), text)
        }
        // `description` stays the coupon's text.
        XCTAssertEqual(result.description, "20% off")
    }

    // MARK: Coupon campaigns in event responses

    private func sendPageView() {
        var answered = false
        let page = PageModel()
        page.category = "Home Page"
        manager.sendPageView(segmentifyObject: page, callback: { _ in answered = true }, onError: { _ in answered = true })
        waitUntil("the page view's answer") { answered }
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    }

    func testTheCouponCampaignsOfAnEventResponseReachTheHandler() {
        lock.lock()
        eventAnswer = [
            "statusCode": "SUCCESS",
            "responses": [[]] as [[Any]],
            "campaigns": [
                [
                    ["instanceId": "scratch-1", "type": "POP_UP_BANNER_SCRATCH", "claimToken": "token-a"],
                    ["instanceId": "popup-1", "type": "POP_UP_BANNER"],
                    ["instanceId": "blank-1", "type": "POP_UP_BANNER", "claimToken": "  "]
                ],
                [
                    ["instanceId": "countdown-1", "type": "POP_UP_BANNER_COUNTDOWN", "claimToken": "token-b"]
                ]
            ]
        ]
        lock.unlock()
        var delivered: [[CouponCampaign]] = []
        var onMain = true
        manager.couponCampaignHandler = { campaigns in
            onMain = onMain && Thread.isMainThread
            delivered.append(campaigns)
        }

        sendPageView()

        XCTAssertEqual(delivered.count, 1)
        XCTAssertEqual(delivered.first, [
            CouponCampaign(instanceId: "scratch-1", type: "POP_UP_BANNER_SCRATCH", claimToken: "token-a"),
            CouponCampaign(instanceId: "countdown-1", type: "POP_UP_BANNER_COUNTDOWN", claimToken: "token-b")
        ])
        XCTAssertTrue(onMain)
    }

    func testTheClaimTokensOfAnEventResponseAreNotLogged() {
        _ = SegmentifyManager.logStatus(isVisible: true)
        lock.lock()
        eventAnswer = [
            "statusCode": "SUCCESS",
            "responses": [[]] as [[Any]],
            "campaigns": [[["instanceId": "wheel-logged", "type": "POP_UP_BANNER_WHEEL", "claimToken": "secret-event-token"]]]
        ]
        lock.unlock()

        sendPageView()

        let logged = loggedLines
        XCTAssertTrue(logged.contains { $0.contains("wheel-logged") && $0.contains("<redacted>") }, "\(logged)")
        XCTAssertFalse(logged.contains { $0.contains("secret-event-token") }, "the claim token was logged: \(logged)")
    }

    func testRedactingKeepsEverythingButTheClaimTokens() {
        let response: [String: Any] = ["statusCode": "SUCCESS", "campaigns": [[["instanceId": "a", "claimToken": "t"]]]]

        let redacted = SegmentifyLog.redactingClaimTokens(response) as? [String: Any]

        XCTAssertEqual(redacted?["statusCode"] as? String, "SUCCESS")
        let campaign = ((redacted?["campaigns"] as? [Any])?.first as? [Any])?.first as? [String: Any]
        XCTAssertEqual(campaign?["instanceId"] as? String, "a")
        XCTAssertEqual(campaign?["claimToken"] as? String, "<redacted>")
        XCTAssertNil(SegmentifyLog.redactingClaimTokens(nil))
    }

    func testTheHandlerIsNotCalledWithoutACouponCampaign() {
        lock.lock()
        eventAnswer = [
            "statusCode": "SUCCESS",
            "responses": [[]] as [[Any]],
            "campaigns": [[["instanceId": "popup-1", "type": "POP_UP_BANNER"]]]
        ]
        lock.unlock()
        var calls = 0
        manager.couponCampaignHandler = { _ in calls += 1 }

        sendPageView()

        XCTAssertEqual(calls, 0)
    }

    func testTheHandlerIsNotCalledForAResponseWithoutCampaigns() {
        var calls = 0
        manager.couponCampaignHandler = { _ in calls += 1 }

        sendPageView()

        XCTAssertEqual(calls, 0)
    }

    // MARK: Copy

    func testCopyCouponCodePutsTheCodeOnThePasteboard() {
        // Not read back from UIPasteboard.general: that waits for the paste
        // permission prompt, and the test run hangs until its timeout.
        let original = SegmentifyManager.writeCouponCode
        defer { SegmentifyManager.writeCouponCode = original }
        var written: [String] = []
        SegmentifyManager.writeCouponCode = { written.append($0) }

        manager.copyCouponCode("SAVE20")

        XCTAssertEqual(written, ["SAVE20"])
    }
}
