import Combine
import Foundation

/// Who is signed in. The demo has no real accounts: whatever is typed is taken.
public struct Profile: Equatable {
    public let email: String
    public let fullName: String
    public let phone: String

    public init(email: String, fullName: String = "", phone: String = "") {
        self.email = email
        self.fullName = fullName
        self.phone = phone
    }
}

/// The channels a user can agree to be contacted on. All but e-mail need a phone number.
public enum ConsentChannel: String, CaseIterable, Identifiable {
    case email, sms, whatsapp, call

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .email: return "E-mail"
        case .sms: return "SMS"
        case .whatsapp: return "WhatsApp"
        case .call: return "Phone call"
        }
    }

    public var needsPhone: Bool { self != .email }
}

/// What the account screens tell the SDK. Each function stands for the events
/// of one step of the account flow; the app's implementation sends both the
/// user events and the CDP events, because customers use either.
public protocol AccountEvents: AnyObject {
    func register(_ profile: Profile)
    func signIn(_ profile: Profile)
    func update(_ profile: Profile)
    func signOut(_ profile: Profile)
    func subscribe(_ channel: ConsentChannel, profile: Profile)
    func unsubscribe(_ channel: ConsentChannel, profile: Profile)
    /// The user's consents as they stand now; a channel that was never set is not in `consents`.
    func traits(_ profile: Profile, consents: [ConsentChannel: Bool])
}

/// The signed-in user and their consents, kept in memory like the basket.
/// Used from the main thread only.
///
/// Functions that can be refused return the reason, for the screen to show,
/// or nil when they went through. A refused call sends nothing.
public final class Account: ObservableObject {
    public static let notSignedIn = "Sign in first."

    @Published public private(set) var profile: Profile?
    /// Only the channels the user has set; the others were never asked.
    @Published public private(set) var consents: [ConsentChannel: Bool] = [:]

    private let events: AccountEvents

    public init(events: AccountEvents) {
        self.events = events
    }

    @discardableResult
    public func register(email: String, fullName: String, phone: String) -> String? {
        let new = Profile(email: trimmed(email), fullName: trimmed(fullName), phone: trimmed(phone))
        if let problem = problem(withEmail: new.email) { return problem }
        profile = new
        consents = [:]
        events.register(new)
        return nil
    }

    @discardableResult
    public func signIn(email: String) -> String? {
        let new = Profile(email: trimmed(email))
        if let problem = problem(withEmail: new.email) { return problem }
        profile = new
        consents = [:]
        events.signIn(new)
        return nil
    }

    /// Changes the name and phone number; the e-mail is what the user is known
    /// by and stays. A consent given for the old phone number does not carry
    /// over to a new one: those channels are turned off first.
    @discardableResult
    public func update(fullName: String, phone: String) -> String? {
        guard let before = profile else { return Account.notSignedIn }
        let after = Profile(email: before.email, fullName: trimmed(fullName), phone: trimmed(phone))
        if after == before { return nil }
        if after.phone != before.phone {
            let given = ConsentChannel.allCases.filter { $0.needsPhone && consents[$0] == true }
            if !given.isEmpty {
                given.forEach { consents[$0] = false }
                given.forEach { events.unsubscribe($0, profile: before) }
                events.traits(before, consents: consents)
            }
        }
        profile = after
        events.update(after)
        return nil
    }

    public func signOut() {
        guard let old = profile else { return }
        profile = nil
        consents = [:]
        events.signOut(old)
    }

    /// Why `channel` cannot be switched now, or nil when it can.
    public func problem(with channel: ConsentChannel) -> String? {
        guard let profile = profile else { return Account.notSignedIn }
        return channel.needsPhone && profile.phone.isEmpty ? "Add a phone number to your profile first." : nil
    }

    @discardableResult
    public func setConsent(_ channel: ConsentChannel, on: Bool) -> String? {
        if let problem = problem(with: channel) { return problem }
        guard let profile = profile else { return Account.notSignedIn }
        // Never set and off are the same to the user, but only a change from on tells the backend something new.
        if (consents[channel] ?? false) == on { return nil }
        consents[channel] = on
        if on {
            events.subscribe(channel, profile: profile)
        } else {
            events.unsubscribe(channel, profile: profile)
        }
        events.traits(profile, consents: consents)
        return nil
    }

    /// Forgets the user without telling the SDK: for "start over", which resets the SDK's own identity.
    public func clear() {
        profile = nil
        consents = [:]
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func problem(withEmail email: String) -> String? {
        email.contains("@") && !email.hasPrefix("@") && !email.hasSuffix("@") ? nil : "Enter an e-mail address."
    }
}
