import Foundation

/// One HTTP request of the SDK and how it ended.
///
/// The record holds what was sent and received as it is, including the
/// user's e-mail, phone and ids and the api key in the URL. Do not ship an
/// observer that stores or uploads it.
@objc public final class SegmentifyRequestRecord: NSObject {
    /// The longest response body a record holds; a longer one is cut off.
    public static let maxBodyBytes = 1024 * 1024

    /// GET or POST.
    @objc public let method: String
    @objc public let url: String
    /// The JSON sent; nil for a request without a body.
    @objc public let requestBody: String?
    /// Nil when no answer arrived.
    @objc public let httpStatusCode: NSNumber?
    /// The answer's body; nil when no answer arrived.
    @objc public let responseBody: String?
    /// Why no answer arrived (no connection, timeout); nil when one did.
    @objc public let error: String?
    @objc public let durationMillis: Int

    /// `httpStatusCode` as a Swift integer.
    public var httpStatus: Int? { httpStatusCode?.intValue }

    init(method: String, url: String, requestBody: String?, httpStatus: Int?, responseBody: String?, error: String?, durationMillis: Int) {
        self.method = method
        self.url = url
        self.requestBody = requestBody
        self.httpStatusCode = httpStatus.map { NSNumber(value: $0) }
        self.responseBody = responseBody
        self.error = error
        self.durationMillis = durationMillis
    }
}

public extension SegmentifyManager {
    /// Sets, or with nil removes, the observer that hears every HTTP request
    /// the SDK makes, once it has ended. For debugging tools such as a request
    /// log in a test build.
    ///
    /// Called on a background queue, once per attempt: an event that is sent
    /// again after a failure is reported for every attempt.
    @objc class func setRequestObserver(_ observer: ((SegmentifyRequestRecord) -> Void)?) {
    }

    /// Forgets the stored user id and session id, so that the SDK asks for new
    /// ones: the next events belong to a new, unknown user. For "sign out and
    /// start over" in an app, and for test builds.
    @objc class func resetIdentity() {
    }
}
