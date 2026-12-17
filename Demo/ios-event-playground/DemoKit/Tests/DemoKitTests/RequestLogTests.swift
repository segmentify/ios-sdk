import XCTest
@testable import DemoKit

/// The developer drawer's list of the SDK's HTTP requests.
final class RequestLogTests: XCTestCase {
    private let log = RequestLog(capacity: 3)

    private func addEvent(_ name: String, status: Int? = 200, error: String? = nil, took: Int = 120) {
        log.add(
            method: "POST",
            url: "https://per2.segmentify.com/add/events/v1.json?apiKey=key",
            status: status,
            error: error,
            tookMillis: took,
            requestBody: "{\"name\":\"\(name)\",\"userId\":\"u\"}",
            responseBody: status == nil ? nil : "{\"statusCode\":\"SUCCESS\"}"
        )
    }

    func testTheNewestRequestComesFirst() {
        addEvent("PAGE_VIEW")
        addEvent("PRODUCT_VIEW")

        XCTAssertEqual(log.requests.map(\.title), ["PRODUCT_VIEW", "PAGE_VIEW"])
    }

    func testEveryAttemptOfAnEventIsItsOwnEntry() {
        addEvent("PAGE_VIEW", status: 503)
        addEvent("PAGE_VIEW")

        XCTAssertEqual(log.requests.map(\.status), [200, 503])
        XCTAssertEqual(Set(log.requests.map(\.id)).count, 2)
    }

    func testAnAnsweredRequestShowsItsPathStatusAndDuration() {
        addEvent("PAGE_VIEW", took: 120)

        XCTAssertEqual(log.requests.first?.summary, "POST /add/events/v1.json · HTTP 200 · 120 ms")
    }

    func testARequestWithoutAnAnswerShowsWhy() {
        addEvent("PAGE_VIEW", status: nil, error: "timeout", took: 30_000)

        XCTAssertEqual(log.requests.first?.summary, "POST /add/events/v1.json · no answer: timeout · 30000 ms")
    }

    func testARequestWithoutAnEventNameIsCalledByItsPath() {
        log.add(method: "GET", url: "https://per2.segmentify.com/get/key?count=2", status: 200, error: nil, tookMillis: 40, requestBody: nil, responseBody: "[\"u\",\"s\"]")

        XCTAssertEqual(log.requests.first?.title, "/get/key")
    }

    func testABodyThatIsNotAnEventIsCalledByItsPath() {
        log.add(method: "POST", url: "https://psh2.segmentify.com/native/subscription/push?apiKey=key", status: 200, error: nil, tookMillis: 40, requestBody: "{\"deviceToken\":\"t\"}", responseBody: "OK")

        XCTAssertEqual(log.requests.first?.title, "/native/subscription/push")
    }

    func testTheBodiesAreKeptForTheDetailView() {
        addEvent("PAGE_VIEW")

        XCTAssertTrue(log.requests.first?.requestBody?.contains("\"userId\":\"u\"") ?? false)
        XCTAssertTrue(log.requests.first?.responseBody?.contains("SUCCESS") ?? false)
    }

    func testOnlyTheNewestRequestsAreKept() {
        for name in ["A", "B", "C", "D"] { addEvent(name) }

        XCTAssertEqual(log.requests.map(\.title), ["D", "C", "B"])
    }

    func testClearEmptiesTheList() {
        addEvent("PAGE_VIEW")
        XCTAssertEqual(log.requests.count, 1)

        log.clear()

        XCTAssertTrue(log.requests.isEmpty)
    }

    func testALongBodyIsCutInTheViewAndSaysHowMuchIsMissing() {
        XCTAssertEqual(HttpRequest.shown("abcdef", limit: 4), "abcd\n… (2 more characters)")
        XCTAssertEqual(HttpRequest.shown("abcd", limit: 4), "abcd")
    }

    func testAMissingBodySaysSo() {
        XCTAssertEqual(HttpRequest.shown(nil), "(nothing)")
        XCTAssertEqual(HttpRequest.shown(""), "(nothing)")
    }
}
