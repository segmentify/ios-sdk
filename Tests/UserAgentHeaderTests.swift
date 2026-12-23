import XCTest
@testable import Segmentify

/// SFY-28912: every request names the SDK, the operating system and the device
/// in the User-Agent header, in the format the backend parses.
final class UserAgentHeaderTests: XCTestCase {
    private let lock = NSLock()
    private var userAgents: [String: String?] = [:]

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        SegmentifyTestSupport.configureSegmentify()
        SegmentifyManager.sharedManager().testingClearNetworkSession()
    }

    override func tearDown() {
        waitUntil("the session request to finish") { SegmentifyManager.sharedManager().testingIsSessionRequestIdle }
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyTestSupport.clearSessionDefaults()
        super.tearDown()
    }

    // MARK: Format

    func testFormat() {
        let header = SegmentifyUserAgent.make(
            sdkVersion: "1.5.0", osVersion: "17.4", model: "iPhone14,2", appId: "com.acme.shop", appVersion: "2.3.1"
        )
        XCTAssertEqual(header, "SegmentifySDK/1.5.0 (ios; iOS 17.4; iPhone14,2) com.acme.shop/2.3.1")
    }

    func testPartsThatAreNotKnownAreLeftOut() {
        XCTAssertEqual(
            SegmentifyUserAgent.make(sdkVersion: "1.5.0", osVersion: "17.4", model: nil, appId: nil, appVersion: nil),
            "SegmentifySDK/1.5.0 (ios; iOS 17.4)"
        )
        XCTAssertEqual(
            SegmentifyUserAgent.make(sdkVersion: "1.5.0", osVersion: "17.4", model: "", appId: "com.acme.shop", appVersion: nil),
            "SegmentifySDK/1.5.0 (ios; iOS 17.4) com.acme.shop"
        )
        XCTAssertEqual(
            SegmentifyUserAgent.make(sdkVersion: "1.5.0", osVersion: "17.4", model: "iPhone14,2", appId: nil, appVersion: "2.3.1"),
            "SegmentifySDK/1.5.0 (ios; iOS 17.4; iPhone14,2)"
        )
    }

    /// gandalf needs a version after "iOS"; the Android and React Native SDKs
    /// send "unknown" when it is missing, and so must this one.
    func testMissingVersionsAreSentAsUnknown() {
        XCTAssertEqual(
            SegmentifyUserAgent.make(sdkVersion: "", osVersion: " ", model: nil, appId: nil, appVersion: nil),
            "SegmentifySDK/unknown (ios; iOS unknown)"
        )
    }

    /// Read without UIKit, so building the header off the main thread is safe.
    func testOperatingSystemVersionComesFromProcessInfo() {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var expected = "\(version.majorVersion).\(version.minorVersion)"
        if version.patchVersion > 0 {
            expected += ".\(version.patchVersion)"
        }
        XCTAssertEqual(SegmentifyUserAgent.operatingSystemVersion(), expected)
    }

    /// The backend splits on `;`, `(`, `)` and spaces, and a header must be ASCII.
    func testCharactersThatWouldBreakTheFormatAreRemoved() {
        let header = SegmentifyUserAgent.make(
            sdkVersion: "1.5.0 beta", osVersion: "17.4 (21E219)", model: "iPhone;14,2 Ayşe", appId: "com.acme/shop app", appVersion: "2.3.1 (45)"
        )
        XCTAssertEqual(header, "SegmentifySDK/1.5.0_beta (ios; iOS 17.4_21E219; iPhone14,2 Aye) com.acmeshopapp/2.3.1_45")
        XCTAssertTrue(header.unicodeScalars.allSatisfy { $0.isASCII })
    }

    /// SFY-29264: "17 4" must not reach the backend as "174".
    func testSpacesInVersionsBecomeUnderscores() {
        XCTAssertEqual(
            SegmentifyUserAgent.make(sdkVersion: "1.5.0 rc 1", osVersion: "17 4", model: "iPhone14,2", appId: "com.acme.shop", appVersion: "2.3 beta"),
            "SegmentifySDK/1.5.0_rc_1 (ios; iOS 17_4; iPhone14,2) com.acme.shop/2.3_beta"
        )
    }

    /// SFY-29264: gandalf refuses a header over 256 characters.
    func testPartsAreCapped() {
        let header = SegmentifyUserAgent.make(
            sdkVersion: "1.5.0",
            osVersion: "12345678901234567890",
            model: String(repeating: "M", count: 60),
            appId: String(repeating: "a", count: 120),
            appVersion: String(repeating: "1", count: 30)
        )
        XCTAssertEqual(
            header,
            "SegmentifySDK/1.5.0 (ios; iOS 1234567890123456; \(String(repeating: "M", count: 50))) "
                + "\(String(repeating: "a", count: 100))/\(String(repeating: "1", count: 24))"
        )
    }

    /// SFY-29264: the `version` file holds `v1.7.0`; Android and React Native send the number only.
    func testCurrentHasNoVersionPrefix() {
        XCTAssertNotNil(
            SegmentifyUserAgent.current.range(of: "^SegmentifySDK/\\d+\\.\\d+\\.\\d+ ", options: .regularExpression),
            SegmentifyUserAgent.current
        )
    }

    func testCurrentDescribesThisSdkAndDevice() {
        let version = SDKVersion.value.replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
        let pattern = "^SegmentifySDK/\(NSRegularExpression.escapedPattern(for: version)) \\(ios; iOS [0-9._]+; [^;()]+\\)"
        XCTAssertNotNil(SegmentifyUserAgent.current.range(of: pattern, options: .regularExpression), SegmentifyUserAgent.current)
    }

    // MARK: Requests

    func testEventAndKeyRequestsCarryTheHeader() {
        MockURLProtocol.requestHandler = { [unowned self] request in
            let url = request.url?.absoluteString ?? ""
            let kind = url.contains("/get/key") ? "key" : (SegmentifyTestSupport.eventName(of: request) ?? "event")
            self.lock.lock()
            self.userAgents[kind] = request.value(forHTTPHeaderField: "User-Agent")
            self.lock.unlock()
            if url.contains("/get/key") {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.emptyEventResponse())
        }

        var answered = false
        let page = SearchPageModel()
        page.query = "shoes"
        SegmentifyManager.sharedManager().sendSearchPageView(segmentifyObject: page) { _ in answered = true }
        waitUntil("the search callback") { answered }

        lock.lock()
        let seen = userAgents
        lock.unlock()
        XCTAssertEqual(seen["key"] ?? nil, SegmentifyUserAgent.current)
        XCTAssertEqual(seen["SEARCH"] ?? nil, SegmentifyUserAgent.current)
    }

    // MARK: Push

    /// The push requests use `URLSession.shared`, not the SDK's session.
    func testPushRequestsCarryTheHeader() {
        MockURLProtocol.requestHandler = { [unowned self] request in
            let path = request.url?.path ?? ""
            self.lock.lock()
            self.userAgents[path] = request.value(forHTTPHeaderField: "User-Agent")
            self.lock.unlock()
            return (SegmentifyTestSupport.httpResponse(for: request), Data("{}".utf8))
        }
        SegmentifyManager.setPushConfig(dataCenterUrlPush: "https://segmentify-sdk.test")
        defer { SegmentifyManager.setPushConfig(dataCenterUrlPush: "") }

        let permission = NotificationModel()
        permission.type = .PERMISSION_INFO
        permission.deviceToken = "token-1"
        permission.userId = "user-1"
        SegmentifyManager.sharedManager().sendNotification(segmentifyObject: permission)

        let view = NotificationModel()
        view.type = .VIEW
        view.instanceId = "push-1"
        SegmentifyManager.sharedManager().sendNotificationInteraction(segmentifyObject: view)

        let subscription = "/native/subscription/push"
        let interaction = "/native/interaction/notification"
        waitUntil("both push requests") {
            self.lock.lock()
            defer { self.lock.unlock() }
            return self.userAgents[subscription] != nil && self.userAgents[interaction] != nil
        }
        lock.lock()
        let seen = userAgents
        lock.unlock()
        XCTAssertEqual(seen[subscription] ?? nil, SegmentifyUserAgent.current)
        XCTAssertEqual(seen[interaction] ?? nil, SegmentifyUserAgent.current)
    }

    // MARK: Model

    /// On the simulator `uname` reports the Mac's architecture (`arm64`); the
    /// simulated device is in the environment.
    func testModelOnTheSimulatorIsTheSimulatedDevice() throws {
        #if targetEnvironment(simulator)
        let simulated = try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"])
        XCTAssertEqual(SegmentifyUserAgent.hardwareModel(), simulated)
        #else
        throw XCTSkip("Only meaningful on the simulator")
        #endif
    }

    /// A sent event's `deviceType` is the model its request's User-Agent names.
    func testEventDeviceTypeIsTheHeaderModel() throws {
        var sent: (deviceType: String?, userAgent: String?)?
        MockURLProtocol.requestHandler = { [unowned self] request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/get/key") {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            if SegmentifyTestSupport.eventName(of: request) == "SEARCH" {
                self.lock.lock()
                sent = (
                    SegmentifyTestSupport.requestBody(of: request)?["deviceType"] as? String,
                    request.value(forHTTPHeaderField: "User-Agent")
                )
                self.lock.unlock()
            }
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.emptyEventResponse())
        }

        var answered = false
        let page = SearchPageModel()
        page.query = "shoes"
        SegmentifyManager.sharedManager().sendSearchPageView(segmentifyObject: page) { _ in answered = true }
        waitUntil("the search callback") { answered }

        lock.lock()
        let search = sent
        lock.unlock()
        let deviceType = try XCTUnwrap(search?.deviceType)
        let userAgent = try XCTUnwrap(search?.userAgent)
        XCTAssertTrue(userAgent.hasSuffix("; \(deviceType))") || userAgent.contains("; \(deviceType)) "), userAgent)
    }
}
