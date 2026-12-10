import Foundation

public enum CdpChannel: String {
    case iosPush = "app_push"
    case email = "email"
    case whatsapp = "whatsapp"
    case sms = "sms"
    case call = "call"
}

public typealias CdpEventsPayload = [String: Any]

/// The number is sent in the field `phone`, which is what the backend reads.
/// It used to be sent as `phoneNumber`, which the backend ignores.
public enum CdpSubscribePayload {
    case iosPush(pushSubscriptionId: String)
    case email(email: String, purpose: String)
    case whatsapp(phoneNumber: String)
    case sms(phoneNumber: String)
    case call(phoneNumber: String)

    public func toDictionary() -> [String: Any] {
        switch self {
        case let .iosPush(pushSubscriptionId):
            return [
                "channel": CdpChannel.iosPush.rawValue,
                "pushSubscriptionId": pushSubscriptionId,
            ]
        case let .email(email, purpose):
            return [
                "channel": CdpChannel.email.rawValue,
                "email": email,
                "purpose": purpose,
            ]
        case let .whatsapp(phoneNumber):
            return [
                "channel": CdpChannel.whatsapp.rawValue,
                "phone": phoneNumber,
            ]
        case let .sms(phoneNumber):
            return [
                "channel": CdpChannel.sms.rawValue,
                "phone": phoneNumber,
            ]
        case let .call(phoneNumber):
            return [
                "channel": CdpChannel.call.rawValue,
                "phone": phoneNumber,
            ]
        }
    }
}

public struct CdpUnsubscribePayload {
    public let channel: CdpChannel
    public let email: String?
    public let phoneNumber: String?

    public init(channel: CdpChannel, email: String? = nil, phoneNumber: String? = nil) {
        self.channel = channel
        self.email = email
        self.phoneNumber = phoneNumber
    }

    public func toDictionary() -> [String: Any] {
        var dictionary: [String: Any] = ["channel": channel.rawValue]

        if let email {
            dictionary["email"] = email
        }
        if let phoneNumber {
            dictionary["phone"] = phoneNumber
        }

        return dictionary
    }
}

enum CdpEventName {
    static let userTraits = "USER_TRAITS"
    static let userIdentify = "USER_IDENTIFY"
    static let userRegister = "USER_REGISTER"
    static let userLogin = "USER_LOGIN"
    static let userLogout = "USER_LOGOUT"
    static let userSubscribe = "USER_SUBSCRIBE"
    static let userUnsubscribe = "USER_UNSUBSCRIBE"

    static let eventsWithProperties: Set<String> = [
        userTraits,
        userIdentify,
        userRegister,
        userLogin,
        userLogout,
        userSubscribe,
        userUnsubscribe,
    ]
}
