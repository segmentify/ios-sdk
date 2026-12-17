import XCTest
@testable import Segmentify

/// SFY-28781: the SDK's requests share one URLSession, so connections are
/// reused and no session is leaked per request.
final class UrlSessionReuseTests: XCTestCase {

    override func tearDown() {
        SegmentifyConnectionManager.resetTestingURLSession()
        super.tearDown()
    }

    func testRequestsShareOneSession() {
        SegmentifyConnectionManager.resetTestingURLSession()

        let first = SegmentifyConnectionManager.urlSession
        let second = SegmentifyConnectionManager.urlSession

        XCTAssertTrue(first === second, "a new URLSession for every request")
    }

    func testTheSessionKeepsItsSettings() {
        SegmentifyConnectionManager.resetTestingURLSession()

        let configuration = SegmentifyConnectionManager.urlSession.configuration

        XCTAssertEqual(configuration.httpMaximumConnectionsPerHost, 3)
        XCTAssertEqual(configuration.timeoutIntervalForRequest, 30)
        XCTAssertEqual(configuration.timeoutIntervalForResource, 30)
    }

    func testATestConfigurationGetsItsOwnSession() {
        let production = SegmentifyConnectionManager.urlSession

        SegmentifyConnectionManager.testing_protocolClasses = [MockURLProtocol.self]
        let testing = SegmentifyConnectionManager.urlSession

        XCTAssertFalse(production === testing)
        XCTAssertTrue(testing === SegmentifyConnectionManager.urlSession)
        XCTAssertTrue(testing.configuration.protocolClasses?.first.map { ObjectIdentifier($0) } == ObjectIdentifier(MockURLProtocol.self))
    }
}
