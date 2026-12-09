import Foundation

/// How one SDK call ended, as far as the app was told.
enum SdkCallState {
    case waiting
    case answered
    case failed
    /// The SDK gives no callback for this call (basket, user and interaction
    /// events): the app cannot know whether it arrived.
    case sent
}

/// One call the demo made to the SDK.
struct SdkCall: Identifiable {
    let id: Int
    let name: String
    let detail: String
    let startedAt: Date
    var state: SdkCallState
    var result: String?
    var tookMillis: Int?

    var title: String {
        [name, detail].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var statusLine: String {
        let took = tookMillis.map { " in \($0) ms" } ?? ""
        switch state {
        case .waiting: return "Waiting for an answer"
        case .answered: return "Answered\(took): \(result ?? "")"
        case .failed: return "Failed\(took): \(result ?? "")"
        case .sent: return "Sent; the SDK reports nothing back for this call"
        }
    }
}

/// What the developer drawer shows: the SDK calls this app made, newest first.
///
/// It records calls and their callbacks, not HTTP requests: the SDK has no
/// hook that lets an app see its requests, retries or response bodies.
/// Used from the main thread only.
final class SdkLog: ObservableObject {
    @Published private(set) var calls: [SdkCall] = []

    private let capacity: Int
    private let now: () -> Date
    private var nextId = 1

    init(capacity: Int = 200, now: @escaping () -> Date = { Date() }) {
        self.capacity = capacity
        self.now = now
    }

    /// Records a call that will be answered later; returns its id for `answered` or `failed`.
    func started(_ name: String, detail: String = "") -> Int {
        add(name, detail: detail, state: .waiting)
    }

    /// Records a call the SDK reports nothing back for.
    @discardableResult
    func sent(_ name: String, detail: String = "") -> Int {
        add(name, detail: detail, state: .sent)
    }

    func answered(_ id: Int, result: String) {
        finish(id, state: .answered, result: result)
    }

    func failed(_ id: Int, error: String) {
        finish(id, state: .failed, result: error)
    }

    func clear() {
        calls.removeAll()
    }

    private func add(_ name: String, detail: String, state: SdkCallState) -> Int {
        let id = nextId
        nextId += 1
        calls.insert(SdkCall(id: id, name: name, detail: detail, startedAt: now(), state: state, result: nil, tookMillis: nil), at: 0)
        if calls.count > capacity {
            calls.removeLast(calls.count - capacity)
        }
        return id
    }

    /// Only a waiting call can be finished, and only once: the first answer stands.
    private func finish(_ id: Int, state: SdkCallState, result: String) {
        guard let index = calls.firstIndex(where: { $0.id == id }), calls[index].state == .waiting else {
            return
        }
        calls[index].state = state
        calls[index].result = result
        calls[index].tookMillis = Int(now().timeIntervalSince(calls[index].startedAt) * 1000)
    }
}
