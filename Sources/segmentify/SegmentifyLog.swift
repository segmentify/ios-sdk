import Foundation

/// The SDK's only way to write a log line (SFY-28782).
enum SegmentifyLog {
    /// Where lines go when logging is on; tests replace it.
    static var sink: (String) -> Void = { Swift.print($0) }

    static func log(_ message: @autoclosure () -> String) {
    }
}
