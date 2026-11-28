import Foundation

/// The signed-in user's e-mail and username, sent with push subscriptions.
/// Kept in the Keychain; versions before SFY-28782 kept them in UserDefaults.
enum SegmentifyIdentity {
    static let legacyEmailKey = "SEGMENTIFY_EMAIL"
    static let legacyUsernameKey = "SEGMENTIFY_USERNAME"

    private static let emailAccount = "email"
    private static let usernameAccount = "username"

    static var storage: KeychainStorage = SystemKeychainStorage(service: "com.segmentify.sdk.identity")

    static var email: String? {
        value(of: emailAccount, legacyKey: legacyEmailKey)
    }

    static var username: String? {
        value(of: usernameAccount, legacyKey: legacyUsernameKey)
    }

    /// Stores both values; a nil value removes the stored one.
    static func store(email: String?, username: String?) {
        migrateIfNeeded()
        storage.set(email.flatMap(nonEmptyData), for: emailAccount)
        storage.set(username.flatMap(nonEmptyData), for: usernameAccount)
    }

    /// Moves values an older version left in UserDefaults to the Keychain and
    /// removes them from UserDefaults. A value already in the Keychain wins.
    static func migrateIfNeeded(defaults: UserDefaults = .standard) {
        for (legacyKey, account) in [(legacyEmailKey, emailAccount), (legacyUsernameKey, usernameAccount)] {
            guard let legacy = defaults.object(forKey: legacyKey) else {
                continue
            }
            if storage.data(for: account) == nil, let data = (legacy as? String).flatMap(nonEmptyData) {
                storage.set(data, for: account)
            }
            defaults.removeObject(forKey: legacyKey)
        }
    }

    private static func value(of account: String, legacyKey: String) -> String? {
        migrateIfNeeded()
        return storage.data(for: account).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func nonEmptyData(_ value: String) -> Data? {
        value.isEmpty ? nil : Data(value.utf8)
    }
}
