import XCTest
@testable import DemoKit

/// The developer drawer's record of the SDK calls the demo made. These tests
/// describe code that already existed without any; they pass from the start.
final class SdkLogTests: XCTestCase {
    private var clock = Date(timeIntervalSince1970: 1_000)
    private lazy var log = SdkLog(capacity: 3, now: { [unowned self] in self.clock })

    func testTheNewestCallComesFirst() {
        _ = log.started("Page view", detail: "Home Page")
        _ = log.started("Product view", detail: "linen-shirt")

        XCTAssertEqual(log.calls.map(\.name), ["Product view", "Page view"])
        XCTAssertEqual(log.calls.first?.title, "Product view · linen-shirt")
    }

    func testAnAnsweredCallSaysWhatCameBackAndHowLongItTook() {
        let id = log.started("Page view", detail: "Home Page")
        clock.addTimeInterval(0.25)

        log.answered(id, result: "2 recommendation(s), 8 product(s)")

        XCTAssertEqual(log.calls.first?.state, .answered)
        XCTAssertEqual(log.calls.first?.tookMillis, 250)
        XCTAssertEqual(log.calls.first?.statusLine, "Answered in 250 ms: 2 recommendation(s), 8 product(s)")
    }

    func testAFailedCallKeepsItsError() {
        let id = log.started("Page view", detail: "Home Page")

        log.failed(id, error: "Server answered with HTTP 503")

        XCTAssertEqual(log.calls.first?.statusLine, "Failed in 0 ms: Server answered with HTTP 503")
    }

    func testTheFirstAnswerStands() {
        let id = log.started("Page view", detail: "Home Page")
        log.failed(id, error: "timeout")

        log.answered(id, result: "late answer")

        XCTAssertEqual(log.calls.first?.state, .failed)
        XCTAssertEqual(log.calls.first?.result, "timeout")
    }

    func testACallWithoutACallbackIsShownAsSentNotAsDelivered() {
        let id = log.sent("Basket add", detail: "linen-shirt-white-m")

        log.answered(id, result: "should not apply")

        XCTAssertEqual(log.calls.first?.state, .sent)
        XCTAssertTrue(log.calls.first?.statusLine.contains("reports nothing back") ?? false)
    }

    func testOnlyTheNewestCallsAreKept() {
        for name in ["A", "B", "C", "D"] { _ = log.started(name) }

        XCTAssertEqual(log.calls.map(\.name), ["D", "C", "B"])
    }

    func testClearEmptiesTheLog() {
        _ = log.started("Page view")

        log.clear()

        XCTAssertTrue(log.calls.isEmpty)
    }
}
