import Foundation
import Segmentify

enum SegmentifyConfiguration {
    static let language = "EN"
    static let currency = "USD"

    static func apply() {
        SegmentifyPushConfiguration.apply()
        _ = SegmentifyManager.logStatus(isVisible: true)
        _ = SegmentifyManager.setSessionKeepSecond(sessionKeepSecond: 604800)
        _ = SegmentifyManager.sharedManager()
    }
}
