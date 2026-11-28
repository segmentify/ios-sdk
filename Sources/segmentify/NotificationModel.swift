//
//  ProductModel.swift
//  Segmentify

import Foundation
import UIKit

public class NotificationModel: Codable {

    
    public var deviceToken:String?
    public var instanceId:String?
    public var interactionId:String?
    /// A Firebase server key is a secret and does not belong in an app.
    @available(*, deprecated, message: "Do not put a Firebase server key in the app. Set providerType instead.")
    public var firebaseServerKey:String?
    public var type:NotificationType?
    public var topic:String?
    public var params:[String:String] = [String:String]()
    public var userId : String?
    public var providerType:ProviderType?
    private var email:String?
    private var userName:String?
    private var osVersion:String?
    private var os:String?

    public init() {
        self.os = "IOS"
        self.osVersion = UIDevice.current.systemVersion
        self.userId = UserDefaults.standard.object(forKey: "SEGMENTIFY_USER_ID") as? String
        
        let email_ = UserDefaults.standard.object(forKey: "SEGMENTIFY_EMAIL") as? String
        let username_ = UserDefaults.standard.object(forKey: "SEGMENTIFY_USERNAME") as? String
        
        if(email_?.isEmpty == false){  self.email = email_}
        if(username_?.isEmpty == false){  self.userName = username_}
        
        // FIREBASE unless the app sets providerType: what every version so far
        // sent (the firebaseServerKey check could never be true here).
        self.providerType = ProviderType.FIREBASE
        
    }
}

