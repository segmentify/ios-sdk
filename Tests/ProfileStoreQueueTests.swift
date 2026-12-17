import XCTest
@testable import Segmentify

/// SFY-28909: a Keychain call that does not return must not hold up another
/// store, nor leave identify waiting for good.
final class ProfileStoreQueueTests: XCTestCase {

    /// A Keychain whose every call waits until the test releases it.
    private final class HangingKeychain: KeychainStorage {
        let released = DispatchSemaphore(value: 0)

        func data(for key: String) -> Data? {
            _ = released.wait(timeout: .now() + 10)
            return nil
        }

        func set(_ data: Data?, for key: String) {
            _ = released.wait(timeout: .now() + 10)
        }

        func delete(key: String) {
            _ = released.wait(timeout: .now() + 10)
        }

        func release() {
            for _ in 0..<20 {
                released.signal()
            }
        }
    }

    private let params: [String: Any] = ["email": "user@example.com"]

    func testAStoreWhoseKeychainHangsDoesNotDelayAnotherStore() {
        let hanging = HangingKeychain()
        defer { hanging.release() }
        let stuck = SecureUserProfileStore(storage: hanging, service: "stuck", keychainTimeout: 10)
        let other = SecureUserProfileStore(storage: InMemoryKeychain(), service: "other")

        stuck.shouldSendIdentify(params) { _ in }
        let answered = expectation(description: "the other store answers")
        other.shouldSendIdentify(params) { _ in answered.fulfill() }

        wait(for: [answered], timeout: 2)
    }

    func testIdentifyIsDecidedWhenTheKeychainDoesNotAnswer() {
        let hanging = HangingKeychain()
        defer { hanging.release() }
        let store = SecureUserProfileStore(storage: hanging, service: "stuck", keychainTimeout: 0.2)

        var decision: Bool?
        let answered = expectation(description: "a decision")
        store.shouldSendIdentify(params) { shouldSend in
            decision = shouldSend
            answered.fulfill()
        }

        wait(for: [answered], timeout: 2)
        XCTAssertEqual(decision, true, "without the stored snapshot the identify must be sent")
    }

    func testSavingCompletesWhenTheKeychainDoesNotAnswer() {
        let hanging = HangingKeychain()
        defer { hanging.release() }
        let store = SecureUserProfileStore(storage: hanging, service: "stuck", keychainTimeout: 0.2)

        let saved = expectation(description: "the save completion")
        store.saveSnapshot(params) { saved.fulfill() }

        wait(for: [saved], timeout: 2)
    }

    func testACompletionIsCalledOnceWhenTheKeychainAnswersLate() {
        let hanging = HangingKeychain()
        let store = SecureUserProfileStore(storage: hanging, service: "stuck", keychainTimeout: 0.2)

        var calls = 0
        let answered = expectation(description: "a decision")
        store.shouldSendIdentify(params) { _ in
            calls += 1
            answered.fulfill()
        }
        wait(for: [answered], timeout: 2)

        hanging.release()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        XCTAssertEqual(calls, 1)
    }
}
