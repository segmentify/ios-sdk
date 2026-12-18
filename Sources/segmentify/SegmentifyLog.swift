import Foundation

/// The SDK's only way to write a log line (SFY-28782). Lines are written only
/// while the app has turned logging on with SegmentifyManager.logStatus(isVisible:),
/// because requests and responses carry the user's e-mail, phone and ids.
enum SegmentifyLog {
    /// Where lines go when logging is on; tests replace it.
    static var sink: (String) -> Void = { Swift.print($0) }

    static func log(_ message: @autoclosure () -> String) {
        guard SegmentifyManager.logStatus else {
            return
        }
        sink("Segmentify: " + message())
    }

    /// The value with every "claimToken" in it replaced by "<redacted>", for
    /// logging an event response: a claim token lets whoever reads the log
    /// claim the visitor's coupon (SFY-28188).
    static func redactingClaimTokens(_ value: Any?) -> Any? {
        switch value {
        case let dictionary as [String: Any]:
            var redacted: [String: Any] = [:]
            for (key, item) in dictionary {
                redacted[key] = key == "claimToken" ? "<redacted>" : (redactingClaimTokens(item) ?? NSNull())
            }
            return redacted
        case let array as [Any]:
            return array.map { redactingClaimTokens($0) ?? NSNull() }
        default:
            return value
        }
    }
}
