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
    /// The JSON sent; nil for a request without a body, and for a coupon
    /// claim, whose body carries a claim token.
    @objc public let requestBody: String?
    /// Nil when no answer arrived.
    @objc public let httpStatusCode: NSNumber?
    /// The answer's body; nil when no answer arrived, and for a coupon claim,
    /// whose answer carries the coupon code. Claim tokens in an event's
    /// answer read `<redacted>`.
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
        SegmentifyRequestObservation.observer = observer
    }

    /// Forgets the stored user id and session id, so that the SDK asks for new
    /// ones: the next events belong to a new, unknown user. For "sign out and
    /// start over" in an app, and for test builds.
    ///
    /// Also forgotten: the banners the user clicked, the push campaign that
    /// brought them in, the profile last sent with `identityUser`, and a user
    /// id stored by an older SDK version (`UserSentUserId`), which nothing
    /// else removes.
    ///
    /// Events that are waiting for a session when this is called are sent for
    /// the new user. A key request that is on its way can still store the ids
    /// it brings.
    @objc class func resetIdentity() {
        sharedManager().forgetIdentity()
    }
}

/// Where the SDK's requests report to the app's observer.
enum SegmentifyRequestObservation {
    private static let lock = NSLock()
    private static var current: ((SegmentifyRequestRecord) -> Void)?

    static var observer: ((SegmentifyRequestRecord) -> Void)? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return current
        }
        set {
            lock.lock()
            current = newValue
            lock.unlock()
        }
    }

    /// `completion`, with the observer told about the request first. The
    /// observer is looked up when the request ends, so setting or removing one
    /// applies to requests that are already on their way.
    ///
    /// With `redactingBodies` the observer hears of the request without its
    /// bodies: a coupon claim carries a claim token and answers with a coupon
    /// code, which are as good as the coupon itself (SFY-28188).
    static func observing(
        _ request: URLRequest,
        redactingBodies: Bool = false,
        _ completion: @escaping (Data?, URLResponse?, Error?) -> Void
    ) -> (Data?, URLResponse?, Error?) -> Void {
        let started = Date()
        return { data, response, error in
            if let observer = observer {
                observer(record(of: request, started: started, data: data, response: response, error: error, redactingBodies: redactingBodies))
            }
            completion(data, response, error)
        }
    }

    private static func record(of request: URLRequest, started: Date, data: Data?, response: URLResponse?, error: Error?, redactingBodies: Bool) -> SegmentifyRequestRecord {
        let status = (response as? HTTPURLResponse)?.statusCode
        // Without an answer there is no body to show, whatever arrived of one.
        // Claim tokens in an event's answer are masked: whoever reads one can
        // claim the visitor's coupon (SFY-28188).
        let body = status == nil || redactingBodies ? nil : data.map {
            SegmentifyLog.redactingClaimTokens(in: String(decoding: $0.prefix(SegmentifyRequestRecord.maxBodyBytes), as: UTF8.self))
        }
        return SegmentifyRequestRecord(
            method: request.httpMethod ?? "GET",
            url: request.url?.absoluteString ?? "",
            requestBody: redactingBodies ? nil : request.httpBody.map { SegmentifyLog.redactingClaimTokens(in: String(decoding: $0, as: UTF8.self)) },
            httpStatus: status,
            responseBody: body,
            error: status == nil ? (error.map { String(describing: $0) } ?? "No response") : nil,
            durationMillis: Int(Date().timeIntervalSince(started) * 1000)
        )
    }
}

