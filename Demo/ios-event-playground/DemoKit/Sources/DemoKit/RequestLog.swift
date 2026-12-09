import Combine
import Foundation

/// One HTTP request of the SDK, as the drawer lists it.
public struct HttpRequest: Identifiable {
    public let id: Int
    public let method: String
    public let url: String
    /// Nil when no answer arrived.
    public let status: Int?
    /// Why no answer arrived; nil when one did.
    public let error: String?
    public let tookMillis: Int
    public let requestBody: String?
    public let responseBody: String?

    /// What the request was for: the event's name when it has one, else the path.
    public var title: String {
        guard let body = requestBody?.data(using: .utf8),
              let event = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let name = event["name"] as? String, !name.isEmpty else {
            return path
        }
        return name
    }

    /// Method, path and how it ended, on one line.
    public var summary: String {
        let ending = status.map { "HTTP \($0)" } ?? "no answer: \(error ?? "unknown reason")"
        return "\(method) \(path) · \(ending) · \(tookMillis) ms"
    }

    /// The URL without host and query: the query only repeats the api key.
    private var path: String {
        let path = URLComponents(string: url)?.path ?? ""
        return path.isEmpty ? url : path
    }

    /// A body as the drawer shows it: a long one is cut, since a search answer
    /// can be hundreds of kilobytes.
    public static func shown(_ body: String?, limit: Int = 4_000) -> String {
        guard let body = body, !body.isEmpty else {
            return "(nothing)"
        }
        guard body.count > limit else {
            return body
        }
        return String(body.prefix(limit)) + "\n… (\(body.count - limit) more characters)"
    }
}

/// The SDK's HTTP requests, newest first, as its request observer reported
/// them: one entry per attempt, so an event that is sent again shows up again.
/// Used from the main thread only.
public final class RequestLog: ObservableObject {
    @Published public private(set) var requests: [HttpRequest] = []

    private let capacity: Int
    private var nextId = 1

    public init(capacity: Int = 200) {
        self.capacity = capacity
    }

    public func add(method: String, url: String, status: Int?, error: String?, tookMillis: Int, requestBody: String?, responseBody: String?) {
        requests.insert(
            HttpRequest(id: nextId, method: method, url: url, status: status, error: error, tookMillis: tookMillis, requestBody: requestBody, responseBody: responseBody),
            at: 0
        )
        nextId += 1
        if requests.count > capacity {
            requests.removeLast(requests.count - capacity)
        }
    }

    public func clear() {
        requests.removeAll()
    }
}
