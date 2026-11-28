import Foundation

/// The signed-in user's e-mail and username, sent with push subscriptions (SFY-28782).
enum SegmentifyIdentity {
    static let legacyEmailKey = "SEGMENTIFY_EMAIL"
    static let legacyUsernameKey = "SEGMENTIFY_USERNAME"

    static var storage: KeychainStorage = SystemKeychainStorage(service: "com.segmentify.sdk.identity")

    static var email: String? { nil }
    static var username: String? { nil }

    static func migrateIfNeeded(defaults: UserDefaults = .standard) {
    }
}
