//
//  SegmentifyConnectionManager.swift
//  Segmentify

import Foundation

class SegmentifyConnectionManager : NSObject, URLSessionDelegate  {
    
    static let timeoutInterval = 10
    static let baseUrl = "/add/events/v1.json?apiKey="
    static let successStatusCode = "SUCCESS"

    /// Waits before each retry of an event; the count is the number of retries.
    /// They grow so that a server in trouble is not asked again at once.
    static let defaultEventRetryDelays: [TimeInterval] = [0.5, 1.5, 4.5]
    /// Replaced in tests.
    static var eventRetryDelays: [TimeInterval] = defaultEventRetryDelays
    
    static let sharedInstance : SegmentifyConnectionManager = {
        let shareManager = SegmentifyConnectionManager()
        return shareManager
    }()
    
    let sessionDelegate: SegmentifyUrlSessionDelegate
    var debugMode = true
    
    func shared() -> SegmentifyConnectionManager {
        return .sharedInstance
    }
    
    override init() {
        sessionDelegate = SegmentifyUrlSessionDelegate()
    }
    
    /// The one session every SDK request goes through (SFY-28781). A session
    /// holds its delegate until it is invalidated, so a session per request
    /// leaked one each time and reused no connection.
    private static var session: URLSession?
    private static let sessionLock = NSLock()

    static var urlSession: URLSession {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        if let session {
            return session
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 30
        configuration.httpMaximumConnectionsPerHost = 3
        if let testing_protocolClasses {
            configuration.protocolClasses = testing_protocolClasses
        }
        let created = URLSession(
            configuration: configuration,
            delegate: SegmentifyUrlSessionDelegate(),
            delegateQueue: nil
        )
        session = created
        return created
    }

    /// Tests: protocol classes for the session; setting them starts a new one.
    static var testing_protocolClasses: [AnyClass]? {
        didSet {
            replaceSession()
        }
    }

    static func resetTestingURLSession() {
        testing_protocolClasses = nil
    }

    /// A task on `session`, or nil when `session` is no longer the SDK's
    /// session. A task cannot be created on an invalidated session, and a
    /// retry must not move to the session that replaced it.
    static func dataTask(
        on session: URLSession,
        with request: URLRequest,
        redactingBodies: Bool = false,
        completionHandler: @escaping (Data?, URLResponse?, Error?) -> Void
    ) -> URLSessionDataTask? {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        guard session === self.session else {
            return nil
        }
        return session.dataTask(with: request, completionHandler: SegmentifyRequestObservation.observing(request, redactingBodies: redactingBodies, completionHandler))
    }

    /// Only tests change the protocol classes: requests still running on the
    /// old session are cancelled, so they cannot reach the next test's mock.
    private static func replaceSession() {
        sessionLock.lock()
        let old = session
        session = nil
        sessionLock.unlock()
        old?.invalidateAndCancel()
    }
    
    func request(urlString: String) {
        guard let url = URL(string: urlString) else {
            log("Invalid URL : \(urlString)")
            return
        }
        var request = URLRequest(url: url)
        SegmentifyUserAgent.apply(to: &request)
        log("Request to : \(url)")
        let dataTask = SegmentifyConnectionManager.urlSession.dataTask(with: request, completionHandler: SegmentifyRequestObservation.observing(request) { data, response, error in
            self.log("Server responded. Error  : \(String(describing: error))")
        })
        dataTask.resume()
    }
    
    /// Sends `requestModel` to the event endpoint.
    ///
    /// Exactly one of `success` and `failure` is called, on the main queue:
    /// `success` for a 2xx answer (with an empty dictionary when the body is not
    /// a JSON object), `failure` for everything else.
    func request<R: SegmentifyRequestProtocol>(requestModel: R, success: @escaping (_ response: [String:AnyObject]) -> Void, failure: @escaping (_ error: Error) -> Void) {

        func fail(_ error: Error) {
            log("Request failed : \(error)")
            DispatchQueue.main.async { failure(error) }
        }

        guard requestModel.isConfigured else {
            fail(SegmentifyNetworkError.notConfigured)
            return
        }

        let urlString = "\(requestModel.dataCenterUrl)\(SegmentifyConnectionManager.baseUrl)\(requestModel.apiKey)"
        guard let url = URL(string: urlString) else {
            fail(SegmentifyNetworkError.invalidURL(urlString))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = requestModel.method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(requestModel.subdomain, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        SegmentifyUserAgent.apply(to: &request)
        request.timeoutInterval = TimeInterval(SegmentifyConnectionManager.timeoutInterval)

        if requestModel.method == "POST" || requestModel.method == "PUT" {
            // JSONSerialization raises an Objective-C exception, which Swift cannot
            // catch, for values it does not support; check before serializing.
            let body = requestModel.toDictionary()
            guard JSONSerialization.isValidJSONObject(body),
                  let data = try? JSONSerialization.data(withJSONObject: body, options: []) else {
                fail(SegmentifyNetworkError.unserializableBody)
                return
            }
            request.httpBody = data
            log("Request to \(url) with body \(String(data: data, encoding: .utf8) ?? "")")
        } else {
            log("Request to \(url)")
        }

        perform(request, on: SegmentifyConnectionManager.urlSession, attempt: 1, success: success, fail: fail)
    }

    /// One attempt at an event request, and the retries after it.
    ///
    /// The request is the one built for the first attempt, body included, so
    /// every retry sends the same event. Retries stay on the session the first
    /// attempt used; when that session has been replaced the event is given up.
    private func perform(
        _ request: URLRequest,
        on session: URLSession,
        attempt: Int,
        success: @escaping (_ response: [String:AnyObject]) -> Void,
        fail: @escaping (_ error: Error) -> Void
    ) {
        func retryOrFail(_ error: Error) {
            let delays = SegmentifyConnectionManager.eventRetryDelays
            guard attempt <= delays.count else {
                fail(error)
                return
            }
            let delay = delays[attempt - 1]
            self.log("Request failed : \(error). Retrying in \(delay) s (\(attempt) of \(delays.count))")
            // Default QoS: utility work can be held back for seconds on a busy device.
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
                self.perform(request, on: session, attempt: attempt + 1, success: success, fail: fail)
            }
        }

        let dataTask = SegmentifyConnectionManager.dataTask(on: session, with: request) { data, response, connectionError in
            if let connectionError = connectionError {
                // A cancelled request was stopped on purpose; anything else
                // means the request got no answer: no connection, a timeout.
                if (connectionError as? URLError)?.code == .cancelled {
                    fail(connectionError)
                } else {
                    retryOrFail(connectionError)
                }
                return
            }
            guard let remoteResponse = response as? HTTPURLResponse else {
                fail(SegmentifyNetworkError.noResponse)
                return
            }
            guard (200...299).contains(remoteResponse.statusCode) else {
                let body = data.flatMap { String(data: $0, encoding: .utf8) }
                let error = SegmentifyNetworkError.httpStatus(remoteResponse.statusCode, body: (body?.isEmpty ?? true) ? nil : body)
                if SegmentifyConnectionManager.isWorthAskingAgain(httpStatus: remoteResponse.statusCode) {
                    retryOrFail(error)
                } else {
                    fail(error)
                }
                return
            }

            let jsonObject = data.flatMap {
                try? JSONSerialization.jsonObject(with: $0, options: .allowFragments)
            } as? [String:AnyObject]
            self.log("Server response code : \(remoteResponse.statusCode), response : \(String(describing: SegmentifyLog.redactingClaimTokens(jsonObject)))")

            // The backend answers 200 even when it refuses an event; asking
            // again would get the same answer, so this is not retried.
            if let statusCode = jsonObject?["statusCode"] as? String, statusCode != SegmentifyConnectionManager.successStatusCode {
                fail(SegmentifyNetworkError.rejected(statusCode: statusCode))
                return
            }

            DispatchQueue.main.async {
                success(jsonObject ?? [:])
            }
        }
        guard let dataTask = dataTask else {
            fail(URLError(.cancelled))
            return
        }
        dataTask.resume()
    }

    // MARK: Coupon claim (SFY-28188)

    static let couponClaimPath = "/coupon/claim/v1.json"
    static let couponClaimTokenPath = "/coupon/claim-token/v1.json"

    /// POSTs `body` as JSON to `path` of the data center, once: no retry, and
    /// not through the event queue.
    ///
    /// The headers are those of an event (Origin, User-Agent, content type),
    /// because the backend accepts a claim token only from the origin it was
    /// issued for. Nothing of the request or the answer is logged or shown to
    /// the request observer: the body carries a claim token and the answer a
    /// coupon code.
    ///
    /// `completion` is called exactly once, on a background queue, with the
    /// answer's JSON object, or nil for no connection, a non-2xx status or a
    /// body that is not a JSON object.
    func postPrivately(
        path: String,
        body: [String: String],
        dataCenterUrl: String,
        apiKey: String,
        subdomain: String,
        completion: @escaping (_ answer: [String: Any]?) -> Void
    ) {
        guard let url = URL(string: "\(dataCenterUrl)\(path)?apiKey=\(apiKey)"),
              let data = try? JSONSerialization.data(withJSONObject: body, options: []) else {
            log("Request to \(path) not sent: invalid URL or body")
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(subdomain, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        SegmentifyUserAgent.apply(to: &request)
        request.timeoutInterval = TimeInterval(SegmentifyConnectionManager.timeoutInterval)
        request.httpBody = data
        log("Request to \(path)")

        let session = SegmentifyConnectionManager.urlSession
        let task = SegmentifyConnectionManager.dataTask(on: session, with: request, redactingBodies: true) { data, response, error in
            if let error = error {
                self.log("Request to \(path) failed : \((error as? URLError)?.code.rawValue ?? -1)")
                completion(nil)
                return
            }
            guard let status = (response as? HTTPURLResponse)?.statusCode else {
                self.log("Request to \(path) got no response")
                completion(nil)
                return
            }
            self.log("Request to \(path) answered HTTP \(status)")
            guard (200...299).contains(status) else {
                completion(nil)
                return
            }
            let answer = data.flatMap { try? JSONSerialization.jsonObject(with: $0, options: []) } as? [String: Any]
            completion(answer)
        }
        guard let task = task else {
            completion(nil)
            return
        }
        task.resume()
    }

    /// The server could not handle the request right now: its own errors (5xx),
    /// a timeout (408) or too many requests (429). Any other 4xx says the
    /// request itself is wrong, and the same request would be refused again.
    static func isWorthAskingAgain(httpStatus: Int) -> Bool {
        httpStatus >= 500 || httpStatus == 408 || httpStatus == 429
    }

    private func log(_ message: @autoclosure () -> String) {
        SegmentifyLog.log(message())
    }
}

/// Why a request to the event endpoint did not produce a usable answer.
enum SegmentifyNetworkError: Error, Equatable {
    case invalidURL(String)
    case unserializableBody
    case noResponse
    /// The server answered with an HTTP error; `body` is what it sent along.
    case httpStatus(Int, body: String?)
    /// The server answered 200 but refused the event; `statusCode` is its
    /// reason, for example NO_SESSIONID, INVALID_EVENT, BOT or TIMEOUT.
    case rejected(statusCode: String)
    /// The request was built before SegmentifyManager.config.
    case notConfigured
}
