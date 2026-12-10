//
//  SearchCampaignModel.swift
//  Segmentify

import Foundation

public class SearchCampaignModel : NSObject {
    public func copy(with zone: NSZone? = nil) -> Any {
        let copy = SearchCampaignModel(instanceId :instanceId,name:name,status:status,devices:devices,searchDelay:searchDelay,minCharacterCount:minCharacterCount,searchUrlPrefix:searchUrlPrefix,mobileItemCount:mobileItemCount,stringSearchAssetTextMap: stringSearchAssetTextMap)
        return copy
    }
    public override init() {}
    
        public var instanceId : String?
        public var name:String?
        public var status:String?
        public var devices:[String]?
        public var searchDelay:Int?
        public var minCharacterCount:Int?
        public var searchUrlPrefix:String?
        public var mobileItemCount:Int?
        public var stringSearchAssetTextMap = [String:SearchAssetTextModel]()
    
    
    public init(instanceId : String?,name:String?,status:String?,devices:[String]?,searchDelay:Int?,minCharacterCount:Int?,searchUrlPrefix:String?,mobileItemCount:Int?,stringSearchAssetTextMap: [String:SearchAssetTextModel] ) {
        self.instanceId = instanceId
        self.name = name
        self.status = status
        self.devices = devices
        self.searchDelay = searchDelay
        self.minCharacterCount = minCharacterCount
        self.searchUrlPrefix = searchUrlPrefix
        self.mobileItemCount = mobileItemCount
        self.stringSearchAssetTextMap = stringSearchAssetTextMap
    }
}
