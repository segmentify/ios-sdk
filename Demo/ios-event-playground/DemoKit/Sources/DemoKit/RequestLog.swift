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
    public var title: String { "" }

    /// Method, path and how it ended, on one line.
    public var summary: String { "" }

    /// A body as the drawer shows it: a long one is cut, since a search answer
    /// can be hundreds of kilobytes.
    public static func shown(_ body: String?, limit: Int = 4_000) -> String { "" }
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

    public func add(method: String, url: String, status: Int?, error: String?, tookMillis: Int, requestBody: String?, responseBody: String?) {}

    public func clear() {}
}
