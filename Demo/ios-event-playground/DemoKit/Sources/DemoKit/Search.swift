import Foundation

/// What the search box shows for a query: products, and for the empty query
/// also what the visitor searched before.
public struct InstantResults: Equatable {
    public let query: String
    public let products: [Product]
    public let lastSearches: [String]
    /// What a tapped result names when it is reported; see `clickInstance`.
    public let instanceId: String?

    public init(query: String, products: [Product], lastSearches: [String], instanceId: String?) {
        self.query = query
        self.products = products
        self.lastSearches = lastSearches.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        self.instanceId = (instanceId ?? "").isEmpty ? nil : instanceId
    }

    /// What a tapped result of an instant search names. The backend counts a
    /// search click for "product" (a result of a query) and "bs_product" (a
    /// product shown before any query), not for the search campaign's own id.
    /// The campaign in the answer says which of the two it was; without one
    /// the query does.
    public static func clickInstance(campaignId: String?, query: String) -> String {
        switch campaignId {
        case "BEFORE_SEARCH": return "bs_product"
        case "SEARCH": return "product"
        default: return query.trimmingCharacters(in: .whitespaces).isEmpty ? "bs_product" : "product"
        }
    }
}

public struct FacetValue: Equatable, Identifiable {
    public let value: String
    public let count: Int
    public let selected: Bool

    public var id: String { value }

    public init(value: String, count: Int, selected: Bool) {
        self.value = value
        self.count = count
        self.selected = selected
    }
}

/// One property the results can be narrowed by, such as brand or size.
public struct SearchFacet: Equatable, Identifiable {
    public let property: String
    public let values: [FacetValue]

    public var id: String { property }

    public init(property: String, values: [FacetValue]) {
        self.property = property
        self.values = values
    }

    /// The facet as the backend describes it; nil when it has no name or no
    /// named value, since neither could be shown.
    public static func described(property: String?, values: [(value: String?, count: Int?)], chosen: [String]) -> SearchFacet? {
        guard let property = property, !property.isEmpty else {
            return nil
        }
        let shown = values.compactMap { item -> FacetValue? in
            guard let value = item.value, !value.isEmpty else {
                return nil
            }
            return FacetValue(value: value, count: item.count ?? 0, selected: chosen.contains(value))
        }
        return shown.isEmpty ? nil : SearchFacet(property: property, values: shown)
    }
}

/// The results page of a submitted query.
public struct FacetedResults: Equatable {
    public let query: String
    public let products: [Product]
    public let facets: [SearchFacet]
    public let total: Int
    public let instanceId: String?

    /// `total` is the backend's count; without one, the products that came back are counted.
    public init(query: String, products: [Product], facets: [SearchFacet], total: Int?, instanceId: String?) {
        self.query = query
        self.products = products
        self.facets = facets
        self.total = total ?? products.count
        self.instanceId = (instanceId ?? "").isEmpty ? nil : instanceId
    }
}

/// How the results are ordered. `smart` is the SDK's default; the other two
/// are not confirmed against the backend's list.
public enum Sort: String, CaseIterable, Identifiable {
    case smart = "SMART_SORTING"
    case priceUp = "PRICE_ASC"
    case priceDown = "PRICE_DESC"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .smart: return "Recommended"
        case .priceUp: return "Price, low to high"
        case .priceDown: return "Price, high to low"
        }
    }
}

/// What search tells Segmentify. The app's implementation calls the SDK; tests
/// use one that writes the calls down.
///
/// No impression and no widget view: the SDK sends both itself for every
/// answer to a search.
public protocol SearchEvents: AnyObject {
    func search(_ query: String, onResults: @escaping (InstantResults) -> Void)
    func searchClick(instanceId: String, product: Product)
    func clearLastSearch(_ keyword: String)
    /// `trigger` says what made the page ask: "keyword" for a new search,
    /// "filter" or "order" for a change to one.
    func facetedSearch(_ query: String, sort: Sort, filters: [(facet: String, values: [String])], trigger: String, onResults: @escaping (FacetedResults) -> Void)
}

/// The search box: which events it sends, and which answers it still wants.
/// Used from the main thread only.
public final class Search {
    private let events: SearchEvents
    /// The query the box is waiting on; an answer to an older one is dropped.
    private var latest: String?

    public init(events: SearchEvents) {
        self.events = events
    }

    /// The box was opened: the empty query, which brings last searches and popular products.
    public func focused(onResults: @escaping (InstantResults) -> Void) {
        typed("", onResults: onResults)
    }

    /// The visitor paused typing. An answer that arrives after a newer query
    /// was sent is not handed over.
    public func typed(_ query: String, onResults: @escaping (InstantResults) -> Void) {
        latest = query
        events.search(query) { [weak self] results in
            if self?.latest == query {
                onResults(results)
            }
        }
    }

    /// A result was tapped. The product view itself is the shop's.
    public func resultTapped(instanceId: String?, product: Product) {
        if let instanceId = instanceId {
            events.searchClick(instanceId: instanceId, product: product)
        }
    }

    /// The visitor removed one of their last searches.
    public func forget(_ keyword: String) {
        events.clearLastSearch(keyword)
    }

    /// A query was submitted: its results page.
    public func results(for query: String) -> ResultsPage {
        ResultsPage(events: events, query: query)
    }
}

/// The results page of one submitted query. It keeps the sorting and the
/// chosen filters; changing either asks again, and says that it is a change
/// and not a new search: the backend leaves filter changes out of its search reports.
public final class ResultsPage {
    public let query: String
    public private(set) var sort: Sort = .smart
    /// Chosen values by facet, in the order the facets were first chosen.
    public private(set) var filters: [(facet: String, values: [String])] = []

    private let events: SearchEvents

    init(events: SearchEvents, query: String) {
        self.events = events
        self.query = query
    }

    public func load(onResults: @escaping (FacetedResults) -> Void) {
        ask("keyword", onResults)
    }

    private func ask(_ trigger: String, _ onResults: @escaping (FacetedResults) -> Void) {
        events.facetedSearch(query, sort: sort, filters: filters, trigger: trigger, onResults: onResults)
    }

    public func sortBy(_ sort: Sort, onResults: @escaping (FacetedResults) -> Void) {
        self.sort = sort
        ask("order", onResults)
    }

    /// Chooses `value` of `facet`, or takes it back when it was chosen.
    public func toggle(facet: String, value: String, onResults: @escaping (FacetedResults) -> Void) {
        if let index = filters.firstIndex(where: { $0.facet == facet }) {
            if let chosen = filters[index].values.firstIndex(of: value) {
                filters[index].values.remove(at: chosen)
            } else {
                filters[index].values.append(value)
            }
            if filters[index].values.isEmpty {
                filters.remove(at: index)
            }
        } else {
            filters.append((facet: facet, values: [value]))
        }
        ask("filter", onResults)
    }
}
