import UIKit
import XCTest
@testable import Segmentify

/// SFY-28782: the SDK writes nothing unless logging is on, and keeps the
/// user's e-mail and username out of UserDefaults.
final class PrivateLoggingTests: XCTestCase {
    private var manager: SegmentifyManager!
    private var keychain: InMemoryKeychain!
    private var lines: [String] = []
    private var originalSink: ((String) -> Void)!
    private var originalStorage: KeychainStorage!

    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(MockURLProtocol.self)
        SegmentifyTestSupport.clearSessionDefaults()
        UserDefaults.standard.removeObject(forKey: SegmentifyIdentity.legacyEmailKey)
        UserDefaults.standard.removeObject(forKey: SegmentifyIdentity.legacyUsernameKey)
        originalStorage = SegmentifyIdentity.storage
        keychain = InMemoryKeychain()
        SegmentifyIdentity.storage = keychain
        originalSink = SegmentifyLog.sink
        SegmentifyLog.sink = { [unowned self] line in self.lines.append(line) }
        _ = SegmentifyManager.logStatus(isVisible: false)
        SegmentifyTestSupport.configureSegmentify()
        manager = SegmentifyManager.sharedManager()
        SegmentifyConnectionManager.testing_protocolClasses = [MockURLProtocol.self]
        MockURLProtocol.requestHandler = { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("/get/key") {
                return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(["user-1", "session-1"]))
            }
            let body: [String: Any] = ["statusCode": "SUCCESS", "responses": [[]] as [[Any]]]
            return (SegmentifyTestSupport.httpResponse(for: request), try SegmentifyTestSupport.jsonData(body))
        }
    }

    override func tearDown() {
        waitUntil("the session request to finish") { self.manager.testingIsSessionRequestIdle }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        URLProtocol.unregisterClass(MockURLProtocol.self)
        MockURLProtocol.requestHandler = nil
        SegmentifyLog.sink = originalSink
        SegmentifyIdentity.storage = originalStorage
        UserDefaults.standard.removeObject(forKey: SegmentifyIdentity.legacyEmailKey)
        UserDefaults.standard.removeObject(forKey: SegmentifyIdentity.legacyUsernameKey)
        _ = SegmentifyManager.logStatus(isVisible: false)
        SegmentifyTestSupport.resetTestNetworking()
        SegmentifyTestSupport.clearSessionDefaults()
        super.tearDown()
    }

    /// What the SDK writes to standard output while `body` runs.
    private func standardOutput(of body: () -> Void) -> String {
        fflush(stdout)
        let pipe = Pipe()
        let original = dup(STDOUT_FILENO)
        dup2(pipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        body()
        fflush(stdout)
        dup2(original, STDOUT_FILENO)
        close(original)
        pipe.fileHandleForWriting.closeFile()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    private func sendPageView(category: String?) {
        var answered = false
        let page = PageModel()
        page.category = category
        manager.sendPageView(segmentifyObject: page, callback: { _ in answered = true }, onError: { _ in answered = true })
        if category != nil {
            waitUntil("the page view") { answered }
        }
    }

    // MARK: Logging

    func testLoggingIsOffUnlessTheAppTurnsItOn() {
        XCTAssertFalse(SegmentifyManager.defaultLogStatus)
    }

    func testNothingIsWrittenWhileLoggingIsOff() {
        let output = standardOutput {
            NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
            sendPageView(category: nil)
            sendPageView(category: "Home Page")
            let user = UserModel()
            manager.sendUserLogin(segmentifyObject: user)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }

        XCTAssertEqual(output.trimmingCharacters(in: .whitespacesAndNewlines), "", "written with logging off")
        XCTAssertEqual(lines, [], "logged with logging off")
    }

    func testLinesGoToTheLoggerWhileLoggingIsOn() {
        _ = SegmentifyManager.logStatus(isVisible: true)

        sendPageView(category: nil)

        XCTAssertTrue(lines.contains { $0.contains("you must fill category") }, "\(lines)")
    }

    // MARK: Identity

    func testLoginKeepsTheEmailAndUsernameOutOfUserDefaults() {
        let user = UserModel()
        user.email = "user@example.com"
        user.externalId = "jane"

        manager.sendUserLogin(segmentifyObject: user)

        XCTAssertNil(UserDefaults.standard.object(forKey: SegmentifyIdentity.legacyEmailKey))
        XCTAssertNil(UserDefaults.standard.object(forKey: SegmentifyIdentity.legacyUsernameKey))
        XCTAssertEqual(SegmentifyIdentity.email, "user@example.com")
        XCTAssertEqual(SegmentifyIdentity.username, "jane")
    }

    func testValuesStoredByAnOlderVersionMoveToTheKeychain() {
        UserDefaults.standard.set("old@example.com", forKey: SegmentifyIdentity.legacyEmailKey)
        UserDefaults.standard.set("old-name", forKey: SegmentifyIdentity.legacyUsernameKey)

        SegmentifyIdentity.migrateIfNeeded()

        XCTAssertNil(UserDefaults.standard.object(forKey: SegmentifyIdentity.legacyEmailKey))
        XCTAssertNil(UserDefaults.standard.object(forKey: SegmentifyIdentity.legacyUsernameKey))
        XCTAssertEqual(SegmentifyIdentity.email, "old@example.com")
        XCTAssertEqual(SegmentifyIdentity.username, "old-name")
    }

    /// The Keychain before the first unlock after a reboot: reads find nothing
    /// and writes are dropped. An app can be launched in the background then.
    private final class LockedKeychain: KeychainStorage {
        func data(for key: String) -> Data? { nil }
        func set(_ data: Data?, for key: String) {}
        func delete(key: String) {}
    }

    func testValuesFromAnOlderVersionAreNotLostWhileTheKeychainIsLocked() {
        UserDefaults.standard.set("old@example.com", forKey: SegmentifyIdentity.legacyEmailKey)
        UserDefaults.standard.set("old-name", forKey: SegmentifyIdentity.legacyUsernameKey)
        SegmentifyIdentity.storage = LockedKeychain()

        SegmentifyIdentity.migrateIfNeeded()

        XCTAssertEqual(UserDefaults.standard.string(forKey: SegmentifyIdentity.legacyEmailKey), "old@example.com", "removed before the Keychain held it")
        XCTAssertEqual(SegmentifyIdentity.email, "old@example.com", "a push sent now would lose the e-mail")
        XCTAssertEqual(SegmentifyIdentity.username, "old-name")

        SegmentifyIdentity.storage = keychain
        SegmentifyIdentity.migrateIfNeeded()

        XCTAssertNil(UserDefaults.standard.object(forKey: SegmentifyIdentity.legacyEmailKey))
        XCTAssertNil(UserDefaults.standard.object(forKey: SegmentifyIdentity.legacyUsernameKey))
        XCTAssertEqual(SegmentifyIdentity.email, "old@example.com")
        XCTAssertEqual(SegmentifyIdentity.username, "old-name")
    }

    func testPushSubscriptionStillCarriesTheEmailAndUsername() throws {
        let user = UserModel()
        user.email = "user@example.com"
        user.externalId = "jane"
        manager.sendUserLogin(segmentifyObject: user)

        let json = String(data: try JSONEncoder().encode(NotificationModel()), encoding: .utf8) ?? ""

        XCTAssertTrue(json.contains("user@example.com"), json)
        XCTAssertTrue(json.contains("jane"), json)
    }
}
