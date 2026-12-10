import XCTest
@testable import Segmentify

/// SFY-28804: an event that failed for a reason that can pass is sent again,
/// with the same policy as the Android SDK (SFY-28805): HTTP 5xx, 408, 429 and
/// requests that got no answer, up to three times with a growing wait.
final class EventRetryTests: XCTestCase {
    private enum Answer {
        case status(Int)
        case noConnection
    }

    private var manager: SegmentifyManager!
    private let lock = NSLock()
    /// Answers for the page views still to come, in order; 200 once it is empty.
    private var script: [Answer] = []
    private var pageViews: [[String: Any]] = []

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        manager.testingClearNetworkSession()
        SegmentifyManager.sessionRetryDelays = [0.01, 0.01]
        script = []
        pageViews = []
        MockURLProtocol.requestHandler = { [unowned self] request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/get/key") {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            let success = try SegmentifyTestSupport.jsonData(["statusCode": "SUCCESS", "responses": [[]] as [[Any]]])
            guard let body = SegmentifyTestSupport.requestBody(of: request), body["name"] as? String == "PAGE_VIEW" else {
                return (SegmentifyTestSupport.httpResponse(for: request), success)
            }
            self.lock.lock()
            self.pageViews.append(body)
            let answer = self.script.isEmpty ? Answer.status(200) : self.script.removeFirst()
            self.lock.unlock()
            switch answer {
            case .noConnection:
                throw URLError(.notConnectedToInternet)
            case .status(let status):
                return (SegmentifyTestSupport.httpResponse(for: request, statusCode: status), status == 200 ? success : Data())
            }
        }
    }

    override func tearDown() {
        waitUntil("the session request to finish") { self.manager.testingIsSessionRequestIdle }
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyManager.sessionRetryDelays = SegmentifyManager.defaultSessionRetryDelays
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyTestSupport.clearSessionDefaults()
        super.tearDown()
    }

    private struct Outcome {
        var answers = 0
        var errors: [SegmentifyError] = []
        /// The bodies of this page view's requests, in the order they arrived.
        var requests: [[String: Any]] = []
    }

    /// Sends one page view the server answers with `answers` (then with 200),
    /// and waits until the app has heard back and no more requests arrive.
    private func pageView(_ category: String, answeredWith answers: [Answer]) -> Outcome {
        lock.lock()
        script = answers
        lock.unlock()
        var outcome = Outcome()
        let page = PageModel()
        page.category = category
        manager.sendPageView(segmentifyObject: page, callback: { _ in outcome.answers += 1 }, onError: { outcome.errors.append($0) })
        waitUntil("an answer to the page view \(category)", state: { self.whereItStopped(category) }) {
            outcome.answers + outcome.errors.count > 0
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        lock.lock()
        outcome.requests = pageViews.filter { $0["category"] as? String == category }
        lock.unlock()
        return outcome
    }

    /// For the message of a wait that timed out: whether the retry was never
    /// made, or made and never answered, and whether the ids were there.
    private func whereItStopped(_ category: String) -> String {
        lock.lock()
        let requests = pageViews.filter { $0["category"] as? String == category }.count
        let left = script.count
        lock.unlock()
        return "\(requests) request(s) for it reached the server, \(left) scripted answer(s) left, " +
            "session request idle: \(manager.testingIsSessionRequestIdle), " +
            "retry waits: \(SegmentifyConnectionManager.eventRetryDelays)"
    }

    func testAServerErrorIsSentAgainAndTheAppGetsTheAnswer() {
        let outcome = pageView("Server Error", answeredWith: [.status(500)])

        XCTAssertEqual(outcome.requests.count, 2)
        XCTAssertEqual(outcome.answers, 1)
        XCTAssertTrue(outcome.errors.isEmpty, "\(outcome.errors)")
    }

    func testTheEventSentAgainIsTheSameEvent() {
        let outcome = pageView("Same Event", answeredWith: [.status(503)])

        XCTAssertEqual(outcome.requests.count, 2)
        XCTAssertEqual(outcome.requests.first as NSDictionary?, outcome.requests.last as NSDictionary?)
    }

    func testTimeoutAndTooManyRequestsAreSentAgain() {
        for status in [408, 429, 502] {
            let outcome = pageView("Status \(status)", answeredWith: [.status(status)])

            XCTAssertEqual(outcome.requests.count, 2, "HTTP \(status)")
            XCTAssertEqual(outcome.answers, 1, "HTTP \(status)")
        }
    }

    func testARequestTheServerRefusesAsWrongIsNotSentAgain() {
        for status in [400, 401, 403, 404, 422] {
            let outcome = pageView("Status \(status)", answeredWith: [.status(status)])

            XCTAssertEqual(outcome.requests.count, 1, "HTTP \(status) was sent again")
            XCTAssertEqual(outcome.errors.map { $0.httpStatus }, [status], "HTTP \(status)")
            XCTAssertEqual(outcome.answers, 0, "HTTP \(status)")
        }
    }

    func testARequestThatGotNoAnswerIsSentAgain() {
        let outcome = pageView("No Connection", answeredWith: [.noConnection])

        XCTAssertEqual(outcome.requests.count, 2)
        XCTAssertEqual(outcome.answers, 1)
        XCTAssertTrue(outcome.errors.isEmpty, "\(outcome.errors)")
    }

    func testAfterThreeRetriesTheLastErrorIsReportedOnce() {
        let outcome = pageView("Always Failing", answeredWith: [.status(500), .status(500), .status(500), .status(503), .status(500)])

        XCTAssertEqual(outcome.requests.count, 4, "one request and three retries")
        XCTAssertEqual(outcome.errors.map { $0.httpStatus }, [503])
        XCTAssertEqual(outcome.answers, 0)
    }

    func testEachRetryWaitsLongerThanTheOneBefore() {
        let waits = SegmentifyConnectionManager.defaultEventRetryDelays

        XCTAssertEqual(waits.count, 3)
        XCTAssertGreaterThan(waits[0], 0)
        XCTAssertEqual(waits, waits.sorted())
        XCTAssertEqual(Set(waits).count, waits.count)
    }
}
