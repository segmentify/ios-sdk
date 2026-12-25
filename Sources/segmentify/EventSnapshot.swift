//
//  EventSnapshot.swift
//  Segmentify

import Foundation

/// An event frozen at the moment the host app asked for it.
///
/// Events that have to wait for a session cannot keep pointing at the shared,
/// mutable request: the next event would overwrite them. A snapshot carries its
/// own payload; only the session ids are filled in when it is finally sent.
///
/// Every event leaves the SDK as a snapshot, which gives it its `eventId`
/// (SFY-30720). The backend drops a basket or checkout event whose id it has
/// already seen, so every event needs a new one, while an event that waits or
/// is sent again after a failed request has to keep its own.
final class EventSnapshot: SegmentifyRequestProtocol {
    let path: String
    let port: String
    let method: String
    let subdomain: String
    let dataCenterUrl: String
    let apiKey: String

    private var body: Dictionary<AnyHashable, Any>

    init(of request: SegmentifyRegisterRequest) {
        path = request.path
        port = request.port
        method = request.method
        subdomain = request.subdomain
        dataCenterUrl = request.dataCenterUrl
        apiKey = request.apiKey
        body = request.toDictionary()
        // Lower case, as the Android SDK sends it; `uuidString` is upper case.
        body["eventId"] = UUID().uuidString.lowercased()
    }

    var eventName: String? {
        body["name"] as? String
    }

    /// Fills in the ids known at send time, as the shared request would carry
    /// them; a captured user id is only kept when none is known now.
    func applySession(userId: String?, sessionId: String?) {
        if let userId = userId {
            body["userId"] = userId
        }
        if let sessionId = sessionId {
            body["sessionId"] = sessionId
        }
    }

    func toDictionary() -> Dictionary<AnyHashable, Any> {
        body
    }
}
