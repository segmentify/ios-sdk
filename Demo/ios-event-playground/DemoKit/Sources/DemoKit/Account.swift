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

    // Not written yet: the tests come first.

    @discardableResult
    public func register(email: String, fullName: String, phone: String) -> String? { nil }

    @discardableResult
    public func signIn(email: String) -> String? { nil }

    @discardableResult
    public func update(fullName: String, phone: String) -> String? { nil }

    public func signOut() {}

    public func problem(with channel: ConsentChannel) -> String? { nil }

    @discardableResult
    public func setConsent(_ channel: ConsentChannel, on: Bool) -> String? { nil }

    public func clear() {}
}
