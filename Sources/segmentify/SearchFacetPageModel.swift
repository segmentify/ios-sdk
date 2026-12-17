//
//  SearchFacetPageModel.swift
//  Segmentify

import Foundation

public class SearchFacetPageModel:SegmentifyObject {
    public override init() {
        type="faceted"
        trigger="keyword"
    }
    public var query:String?
    public var type:String?
    public var ordering:FacetedOrdering?
    /// What made the app ask: "keyword" (the default) for a new search,
    /// "filter" for a changed filter, "order" for a changed sorting, "page"
    /// for another page of the same results. The backend's search Insights
    /// count only new searches, so "filter" and "page" searches are left out
    /// of them.
    public var trigger:String?
    public var filters:[FacetedFilter]?
}
