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
    ///
    /// A value leaves UserDefaults only once the Keychain holds one: before the
    /// first unlock after a reboot the Keychain refuses writes, and an app can
    /// be launched in the background then. The next call finishes the move.
    static func migrateIfNeeded(defaults: UserDefaults = .standard) {
        for (legacyKey, account) in [(legacyEmailKey, emailAccount), (legacyUsernameKey, usernameAccount)] {
            guard let legacy = defaults.object(forKey: legacyKey) else {
                continue
            }
            guard let data = (legacy as? String).flatMap(nonEmptyData) else {
                defaults.removeObject(forKey: legacyKey)
                continue
            }
            if storage.data(for: account) == nil {
                storage.set(data, for: account)
            }
            if storage.data(for: account) != nil {
                defaults.removeObject(forKey: legacyKey)
            }
        }
    }

    /// The stored value, or the one an older version left in UserDefaults
    /// while the Keychain cannot take it yet.
    private static func value(of account: String, legacyKey: String, defaults: UserDefaults = .standard) -> String? {
        migrateIfNeeded(defaults: defaults)
        if let data = storage.data(for: account) {
            return String(data: data, encoding: .utf8)
        }
        return defaults.string(forKey: legacyKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func nonEmptyData(_ value: String) -> Data? {
        value.isEmpty ? nil : Data(value.utf8)
    }
}
