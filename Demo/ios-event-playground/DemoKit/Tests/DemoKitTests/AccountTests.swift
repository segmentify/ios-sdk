import XCTest
@testable import DemoKit

/// Writes down what the account screens would send, by the names the backend receives.
private final class FakeAccountEvents: AccountEvents {
    var sent: [String] = []

    private func who(_ profile: Profile) -> String {
        [profile.email, profile.fullName, profile.phone].filter { !$0.isEmpty }.joined(separator: " | ")
    }

    func register(_ profile: Profile) {
        sent.append("USER_OPERATIONS signup \(who(profile))")
        sent.append("USER_REGISTER \(who(profile))")
    }

    func signIn(_ profile: Profile) {
        sent.append("USER_OPERATIONS signin \(who(profile))")
        sent.append("USER_LOGIN \(who(profile))")
        sent.append("USER_IDENTIFY \(who(profile))")
    }

    func update(_ profile: Profile) {
        sent.append("USER_OPERATIONS update \(who(profile))")
    }

    func signOut(_ profile: Profile) {
        sent.append("USER_OPERATIONS signout \(who(profile))")
        sent.append("USER_LOGOUT \(who(profile))")
    }

    func subscribe(_ channel: ConsentChannel, profile: Profile) {
        sent.append("USER_SUBSCRIBE \(channel.rawValue) \(channel.needsPhone ? profile.phone : profile.email)")
    }

    func unsubscribe(_ channel: ConsentChannel, profile: Profile) {
        sent.append("USER_UNSUBSCRIBE \(channel.rawValue) \(channel.needsPhone ? profile.phone : profile.email)")
    }

    func traits(_ profile: Profile, consents: [ConsentChannel: Bool]) {
        let set = ConsentChannel.allCases.compactMap { channel in consents[channel].map { "\(channel.rawValue)=\($0 ? "on" : "off")" } }
        sent.append("USER_TRAITS " + set.joined(separator: ","))
    }
}

/// The account flow of the shared screen list: which events each step sends.
final class AccountTests: XCTestCase {
    private let events = FakeAccountEvents()
    private lazy var account = Account(events: events)

    private func signedIn(phone: String = "") {
        XCTAssertNil(account.register(email: "ada@example.com", fullName: "Ada", phone: phone))
        events.sent.removeAll()
    }

    func testRegisteringSendsTheUserEventAndTheCdpEventAndSignsIn() {
        let problem = account.register(email: " ada@example.com ", fullName: "Ada Lovelace", phone: "+15550100")

        XCTAssertNil(problem)
        XCTAssertEqual(events.sent, [
            "USER_OPERATIONS signup ada@example.com | Ada Lovelace | +15550100",
            "USER_REGISTER ada@example.com | Ada Lovelace | +15550100",
        ])
        XCTAssertEqual(account.profile, Profile(email: "ada@example.com", fullName: "Ada Lovelace", phone: "+15550100"))
    }

    func testRegisteringWithoutAnEmailAddressSendsNothingAndSaysWhy() {
        for email in ["", "ada", "@example.com", "ada@"] {
            XCTAssertEqual(account.register(email: email, fullName: "Ada", phone: ""), "Enter an e-mail address.", "for '\(email)'")
        }

        XCTAssertEqual(events.sent, [])
        XCTAssertNil(account.profile)
    }

    func testSigningInSendsTheUserEventTheCdpLoginAndTheIdentity() {
        XCTAssertNil(account.signIn(email: "ada@example.com"))

        XCTAssertEqual(events.sent, ["USER_OPERATIONS signin ada@example.com", "USER_LOGIN ada@example.com", "USER_IDENTIFY ada@example.com"])
        XCTAssertEqual(account.profile, Profile(email: "ada@example.com"))
    }

    func testSigningInWithoutAnEmailAddressSendsNothing() {
        XCTAssertEqual(account.signIn(email: "ada"), "Enter an e-mail address.")

        XCTAssertEqual(events.sent, [])
        XCTAssertNil(account.profile)
    }

    func testEditingTheProfileSendsAnUpdateWithTheNewValuesAndKeepsTheEmail() {
        signedIn()

        XCTAssertNil(account.update(fullName: "Ada King", phone: "+15550199"))

        XCTAssertEqual(events.sent, ["USER_OPERATIONS update ada@example.com | Ada King | +15550199"])
        XCTAssertEqual(account.profile, Profile(email: "ada@example.com", fullName: "Ada King", phone: "+15550199"))
    }

    func testSavingAProfileThatDidNotChangeSendsNothing() {
        signedIn()

        XCTAssertNil(account.update(fullName: " Ada ", phone: ""))

        XCTAssertEqual(events.sent, [])
    }

    func testEditingTheProfileWhenNobodyIsSignedInIsRefused() {
        XCTAssertEqual(account.update(fullName: "Ada", phone: ""), "Sign in first.")

        XCTAssertEqual(events.sent, [])
    }

    func testSigningOutSendsTheUserEventAndTheCdpLogoutAndForgetsTheUser() {
        signedIn()
        account.setConsent(.email, on: true)
        events.sent.removeAll()

        account.signOut()

        XCTAssertEqual(events.sent, ["USER_OPERATIONS signout ada@example.com | Ada", "USER_LOGOUT ada@example.com | Ada"])
        XCTAssertNil(account.profile)
        XCTAssertEqual(account.consents, [:])
    }

    func testSigningOutWhenNobodyIsSignedInSendsNothing() {
        account.signOut()

        XCTAssertEqual(events.sent, [])
    }

    func testGivingAConsentSubscribesAndSendsTheConsentsAsTraits() {
        signedIn()

        XCTAssertNil(account.setConsent(.email, on: true))

        XCTAssertEqual(events.sent, ["USER_SUBSCRIBE email ada@example.com", "USER_TRAITS email=on"])
        XCTAssertEqual(account.consents, [.email: true])
    }

    func testTakingAConsentBackUnsubscribes() {
        signedIn(phone: "+15550100")
        account.setConsent(.email, on: true)
        account.setConsent(.sms, on: true)
        events.sent.removeAll()

        XCTAssertNil(account.setConsent(.sms, on: false))

        XCTAssertEqual(events.sent, ["USER_UNSUBSCRIBE sms +15550100", "USER_TRAITS email=on,sms=off"])
    }

    func testAPhoneChannelIsSubscribedWithThePhoneNumber() {
        signedIn(phone: "+15550100")

        for channel in [ConsentChannel.sms, .whatsapp, .call] {
            XCTAssertNil(account.setConsent(channel, on: true))
        }

        XCTAssertEqual(
            events.sent.filter { $0.hasPrefix("USER_SUBSCRIBE") },
            ["USER_SUBSCRIBE sms +15550100", "USER_SUBSCRIBE whatsapp +15550100", "USER_SUBSCRIBE call +15550100"]
        )
    }

    func testAPhoneChannelWithoutAPhoneNumberIsRefused() {
        signedIn()

        XCTAssertEqual(account.setConsent(.sms, on: true), "Add a phone number to your profile first.")
        XCTAssertNotNil(account.problem(with: .whatsapp))
        XCTAssertNil(account.problem(with: .email))

        XCTAssertEqual(events.sent, [])
        XCTAssertEqual(account.consents, [:])
    }

    func testAConsentThatDoesNotChangeSendsNothing() {
        signedIn()

        // Never asked and off are the same to the user: turning off what was never on is not news.
        XCTAssertNil(account.setConsent(.email, on: false))
        account.setConsent(.email, on: true)
        events.sent.removeAll()
        XCTAssertNil(account.setConsent(.email, on: true))

        XCTAssertEqual(events.sent, [])
    }

    func testAConsentWhenNobodyIsSignedInIsRefused() {
        XCTAssertEqual(account.setConsent(.email, on: true), "Sign in first.")

        XCTAssertEqual(events.sent, [])
    }

    func testANewPhoneNumberTurnsOffWhatWasAgreedForTheOldOne() {
        signedIn(phone: "+15550100")
        account.setConsent(.email, on: true)
        account.setConsent(.sms, on: true)
        events.sent.removeAll()

        XCTAssertNil(account.update(fullName: "Ada", phone: "+15550199"))

        // Unsubscribed with the old number, before the update tells the backend the new one.
        XCTAssertEqual(events.sent, [
            "USER_UNSUBSCRIBE sms +15550100",
            "USER_TRAITS email=on,sms=off",
            "USER_OPERATIONS update ada@example.com | Ada | +15550199",
        ])
        XCTAssertEqual(account.consents, [.email: true, .sms: false])
    }

    func testSigningInAsSomeoneElseStartsWithoutTheFirstUsersConsents() {
        signedIn()
        account.setConsent(.email, on: true)

        account.signIn(email: "grace@example.com")

        XCTAssertEqual(account.consents, [:])
    }

    func testStartingOverForgetsTheUserWithoutSendingAnything() {
        signedIn()

        account.clear()

        XCTAssertNil(account.profile)
        XCTAssertEqual(events.sent, [])
    }
}
