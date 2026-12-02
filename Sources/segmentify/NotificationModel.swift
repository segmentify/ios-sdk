//
//  ProductModel.swift
//  Segmentify

import Foundation
import UIKit

public class NotificationModel: Codable {

    
    public var deviceToken:String?
    public var instanceId:String?
    public var interactionId:String?
    /// The send request's correlationId from the push (`userInfo["correlationId"]`); sent back on VIEW/CLICK.
    public var correlationId:String?
    /// Unifonic reference ids from the push (`mccCampaignId`, `notificationId`, `subscriptionId`); sent back on
    /// VIEW/CLICK so the report rows are tied to the send request and the device.
    public var mccCampaignId:String?
    public var notificationId:String?
    public var subscriptionId:String?
    public var firebaseServerKey:String?
    public var type:NotificationType?
    public var topic:String?
    public var params:[String:String] = [String:String]()
    public var userId : String?
    public var providerType:ProviderType?
    public var sdkVersion:String?
    private var email:String?
    private var userName:String?
    private var osVersion:String?
    private var os:String?

    public init() {
        
        if(self.type != NotificationType.PERMISSION_INFO){
            self.deviceToken = nil
        }
        
        self.os = "IOS"
        self.osVersion = UIDevice.current.systemVersion
        self.userId = UserDefaults.standard.object(forKey: "SEGMENTIFY_USER_ID") as? String
        
        let email_ = UserDefaults.standard.object(forKey: "SEGMENTIFY_EMAIL") as? String
        let username_ = UserDefaults.standard.object(forKey: "SEGMENTIFY_USERNAME") as? String
        
        if(email_?.isEmpty == false){  self.email = email_}
        if(username_?.isEmpty == false){  self.userName = username_}
        
        if(self.firebaseServerKey?.isEmpty == true){ self.providerType = ProviderType.APNS } else { self.providerType = ProviderType.FIREBASE}
        
    }

    /// Builds a VIEW/CLICK model from a Segmentify push's `userInfo`,
    /// copying instanceId and the reference ids (correlationId, mccCampaignId, notificationId, subscriptionId and
    /// the userId the push was sent to) so shown/clicked can be tied to the send request and the device,
    /// and the provider (FIREBASE/APNS) inferred from the payload so VIEW and CLICK report the same one.
    public static func fromPush(userInfo: [AnyHashable: Any], type: NotificationType) -> NotificationModel {
        return fromPush(payload: SegmentifyPushPayload(userInfo: userInfo), type: type)
    }

    /// Same as `fromPush(userInfo:type:)` for an already parsed payload. This is the single place
    /// that copies push fields into a VIEW/CLICK model.
    public static func fromPush(payload: SegmentifyPushPayload, type: NotificationType) -> NotificationModel {
        let model = NotificationModel()
        model.type = type
        model.instanceId = payload.instanceId
        model.correlationId = payload.correlationId
        model.mccCampaignId = payload.mccCampaignId
        model.notificationId = payload.notificationId
        model.subscriptionId = payload.subscriptionId
        // the push's own user; the stored SDK user stays when the push has none
        if let userId = payload.userId {
            model.userId = userId
        }
        model.providerType = payload.providerType
        return model
    }

    /// Drops blank reference ids (push-sender sends "" when it has none, and an app may set them by hand)
    /// so they are not reported.
    func dropBlankReferenceIds() {
        correlationId = NotificationModel.nonBlank(correlationId)
        mccCampaignId = NotificationModel.nonBlank(mccCampaignId)
        notificationId = NotificationModel.nonBlank(notificationId)
        subscriptionId = NotificationModel.nonBlank(subscriptionId)
    }

    private static func nonBlank(_ value: String?) -> String? {
        guard let value = value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }
}

