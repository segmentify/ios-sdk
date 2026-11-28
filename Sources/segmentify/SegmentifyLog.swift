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
}
