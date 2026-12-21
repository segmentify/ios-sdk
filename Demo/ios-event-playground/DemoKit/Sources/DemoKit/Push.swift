import Combine
import Foundation

/// Whether the user lets the app show notifications.
public enum PushPermission: Equatable {
    case notAsked, granted, denied
}

/// What a link in a notification asks the app to open.
public enum LinkTarget: Equatable, Identifiable {
    case product(String)
    case category(String)

    public var id: String {
        switch self {
        case .product(let id): return "product/\(id)"
        case .category(let name): return "category/\(name)"
        }
    }
}

public let linkScheme = "velamarket://"

/// The demo's own links: `velamarket://product/<id>` and
/// `velamarket://category/<name>`. Nil for anything else: what a panel user
/// types as a campaign's link is free text, and the app cannot guess a screen
/// from a web address.
public func linkTarget(_ link: String?) -> LinkTarget? {
    guard let trimmed = link?.trimmingCharacters(in: .whitespacesAndNewlines),
          trimmed.lowercased().hasPrefix(linkScheme) else { return nil }
    let rest = String(trimmed.dropFirst(linkScheme.count))
    guard let slash = rest.firstIndex(of: "/") else { return nil }
    let kind = rest[..<slash].lowercased()
    var value = String(rest[rest.index(after: slash)...])
    if let query = value.firstIndex(of: "?") { value = String(value[..<query]) }
    value = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        .replacingOccurrences(of: "%20", with: " ")
        .trimmingCharacters(in: .whitespaces)
    if value.isEmpty { return nil }
    switch kind {
    case "product": return .product(value)
    case "category": return .category(value)
    default: return nil
    }
}

/// A button of a notification, as the SDK reads it from the push.
public struct PushButton: Equatable {
    public let actionId: String
    public let title: String
    public let link: String?

    public init(actionId: String, title: String, link: String?) {
        self.actionId = actionId
        self.title = title
        self.link = link
    }
}

/// A notification as the push screen shows it. The app target builds it from
/// the SDK's `SegmentifyPushPayload` and keeps that payload under `id`, to
/// report a view or a click of it later.
public struct PushNotice: Equatable {
    public let id: String
    public let title: String
    public let message: String
    public let link: String?
    /// The campaign; without it a view or a click cannot be reported.
    public let campaign: String?
    public let buttons: [PushButton]

    public init(id: String = "", title: String, message: String, link: String?, campaign: String?, buttons: [PushButton] = []) {
        self.id = id
        self.title = title
        self.message = message
        self.link = link
        self.campaign = campaign
        self.buttons = buttons
    }
}

/// What the push screen tells the SDK. Each function stands for one step of
/// the push flow of the shared screen list.
public protocol PushEvents: AnyObject {
    /// The push subscription: this device's `token` for the current user.
    func register(token: String)
    /// A notification arrived (notification view).
    func received(_ notice: PushNotice)
    /// A notification, or its button `actionId`, was tapped.
    func clicked(_ notice: PushNotice, actionId: String?)
}

/// The push flow: permission, the device's token, the subscription, and what
/// arrives and is tapped. Kept in memory; the app tells it what the system
/// says. Used from the main thread only.
///
/// `knowsProduct` says whether the shop has loaded a product: the SDK cannot
/// look one up by its id, so a link to a product the app has not seen cannot
/// be opened.
public final class Push: ObservableObject {
    @Published public private(set) var permission = PushPermission.notAsked
    @Published public private(set) var token: String?
    /// The token the subscription was last sent with; nil until it has been sent.
    @Published public private(set) var registeredToken: String?
    /// The last notification that arrived or was tapped.
    @Published public private(set) var last: PushNotice?
    /// A screen a tapped link asks for; the app shows it and calls `opened()`.
    @Published public private(set) var open: LinkTarget?
    /// Why the last link was not opened, for the push screen to show.
    @Published public private(set) var note: String?

    private let events: PushEvents
    private let knowsProduct: (String) -> Bool

    public init(events: PushEvents, knowsProduct: @escaping (String) -> Bool = { _ in false }) {
        self.events = events
        self.knowsProduct = knowsProduct
    }

    public func permissionIs(granted: Bool) {
        permission = granted ? .granted : .denied
        registerIfReady()
    }

    public func tokenIs(_ value: String) {
        if value.trimmingCharacters(in: .whitespaces).isEmpty { return }
        token = value
        registerIfReady()
    }

    /// Sends the subscription once per token, and only with permission: without it nothing can be shown.
    private func registerIfReady() {
        guard let token = token, permission == .granted, registeredToken != token else { return }
        registeredToken = token
        events.register(token: token)
    }

    /// Sends the subscription again, for a tester who changed the user. Refused without permission or a token.
    @discardableResult
    public func registerAgain() -> String? {
        guard permission == .granted else { return "Allow notifications first." }
        guard let token = token else { return "The device has no token yet." }
        registeredToken = token
        events.register(token: token)
        return nil
    }

    public func received(_ notice: PushNotice) {
        last = notice
        events.received(notice)
    }

    /// A notification was tapped, on the button `actionId` if any; its link is opened when the app can.
    public func tapped(_ notice: PushNotice, actionId: String? = nil) {
        last = notice
        events.clicked(notice, actionId: actionId)
        if let button = notice.buttons.first(where: { $0.actionId == actionId }) {
            follow(button.link)
        } else {
            follow(notice.link)
        }
    }

    /// Opens `link` as a tapped notification would, without sending anything: the screen's test link.
    public func follow(_ link: String?) {
        open = nil
        guard let link = link, !link.trimmingCharacters(in: .whitespaces).isEmpty else {
            note = nil
            return
        }
        guard let target = linkTarget(link) else {
            note = "Not a link this app can open: \(link). It opens \(linkScheme)product/<id> and \(linkScheme)category/<name>."
            return
        }
        if case .product(let id) = target, !knowsProduct(id) {
            note = "The link names product \(id), which the app has not loaded. The SDK cannot look a product up by its id."
            return
        }
        note = nil
        open = target
    }

    /// The app showed what `open` asked for.
    public func opened() {
        open = nil
    }

    /// Start over: the next subscription is for the new user. The permission and the token belong to the device and stay.
    public func clear() {
        registeredToken = nil
        last = nil
        open = nil
        note = nil
    }
}
