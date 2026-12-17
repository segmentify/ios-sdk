import XCTest
@testable import DemoKit

private let shirt = Product(id: "shirt-1", name: "Linen Shirt", price: 49, image: nil, categories: ["Clothing"], url: nil)
private let mug = Product(id: "mug-1", name: "Stoneware Mug", price: 24, image: nil, categories: ["Home"], url: nil)

/// Writes down what search would send. Answers at once, unless `hold` is set:
/// then answers wait in `held` until the test releases them, in any order.
private final class FakeSearchEvents: SearchEvents {
    var sent: [String] = []
    var hold = false
    var held: [String: () -> Void] = [:]

    func search(_ query: String, onResults: @escaping (InstantResults) -> Void) {
        sent.append("SEARCH '\(query)'")
        let answer = {
            onResults(query.isEmpty
                ? InstantResults(query: "", products: [mug], lastSearches: ["linen", "mug"], instanceId: "inst-search")
                : InstantResults(query: query, products: [shirt], lastSearches: [], instanceId: "inst-search"))
        }
        if hold { held[query] = answer } else { answer() }
    }

    func searchClick(instanceId: String, product: Product) {
        sent.append("INTERACTION search \(instanceId) \(product.id)")
    }

    func clearLastSearch(_ keyword: String) {
        sent.append("USER_OPERATIONS delete-last-search \(keyword)")
    }

    func facetedSearch(_ query: String, sort: Sort, filters: [(facet: String, values: [String])], trigger: String, onResults: @escaping (FacetedResults) -> Void) {
        let chosen = filters.map { "\($0.facet)=\($0.values.joined(separator: ","))" }.joined(separator: ";")
        sent.append("SEARCH faceted '\(query)' \(sort.rawValue) [\(chosen)] \(trigger)")
        onResults(FacetedResults(query: query, products: [shirt, mug], facets: [], total: 2, instanceId: "inst-faceted"))
    }
}

/// The search flow of the shared screen list: which events each step sends.
final class SearchTests: XCTestCase {
    private let events = FakeSearchEvents()
    private lazy var search = Search(events: events)

    // The search box

    func testOpeningTheBoxAsksWithAnEmptyQueryAndGetsLastSearchesAndPopularProducts() {
        var results: InstantResults?

        search.focused { results = $0 }

        XCTAssertEqual(events.sent, ["SEARCH ''"])
        XCTAssertEqual(results?.lastSearches, ["linen", "mug"])
        XCTAssertEqual(results?.products, [mug])
    }

    func testATypedQueryIsSearched() {
        var results: InstantResults?

        search.typed("shirt") { results = $0 }

        XCTAssertEqual(events.sent, ["SEARCH 'shirt'"])
        XCTAssertEqual(results?.products, [shirt])
    }

    func testAnAnswerToAnOlderQueryIsDropped() {
        events.hold = true
        var shown: [String] = []
        search.typed("sh") { shown.append($0.query) }
        search.typed("shirt") { shown.append($0.query) }
        XCTAssertEqual(events.held.count, 2)

        // The later query is answered first, the earlier one after it.
        events.held["shirt"]?()
        events.held["sh"]?()

        XCTAssertEqual(shown, ["shirt"])
    }

    func testATappedResultIsReportedToItsCampaign() {
        search.resultTapped(instanceId: "inst-search", product: shirt)

        XCTAssertEqual(events.sent, ["INTERACTION search inst-search shirt-1"])
    }

    func testATappedResultWithoutACampaignIsNotReported() {
        search.focused { _ in }

        search.resultTapped(instanceId: nil, product: shirt)

        XCTAssertEqual(events.sent, ["SEARCH ''"])
    }

    func testForgettingALastSearchTellsSegmentify() {
        search.forget("linen")

        XCTAssertEqual(events.sent, ["USER_OPERATIONS delete-last-search linen"])
    }

    // The results page

    func testASubmittedQueryAsksForItsResultsPage() {
        var results: FacetedResults?

        search.results(for: "shirt").load { results = $0 }

        XCTAssertEqual(events.sent, ["SEARCH faceted 'shirt' SMART_SORTING [] keyword"])
        XCTAssertEqual(results?.total, 2)
    }

    func testChoosingAFilterAsksAgainWithIt() {
        let page = search.results(for: "shirt")
        page.load { _ in }

        page.toggle(facet: "color", value: "White") { _ in }
        page.toggle(facet: "color", value: "Blue") { _ in }

        XCTAssertEqual(events.sent.last, "SEARCH faceted 'shirt' SMART_SORTING [color=White,Blue] filter")
        XCTAssertEqual(events.sent.count, 3)
    }

    func testTakingAFilterBackAsksAgainWithoutIt() {
        let page = search.results(for: "shirt")
        page.toggle(facet: "color", value: "White") { _ in }

        page.toggle(facet: "color", value: "White") { _ in }

        XCTAssertEqual(events.sent, ["SEARCH faceted 'shirt' SMART_SORTING [color=White] filter", "SEARCH faceted 'shirt' SMART_SORTING [] filter"])
        XCTAssertTrue(page.filters.isEmpty)
    }

    func testChangingTheSortingAsksAgainAndKeepsTheFilters() {
        let page = search.results(for: "shirt")
        page.toggle(facet: "color", value: "White") { _ in }

        page.sortBy(.priceUp) { _ in }

        XCTAssertEqual(events.sent.last, "SEARCH faceted 'shirt' PRICE_ASC [color=White] order")
        XCTAssertEqual(page.sort, .priceUp)
    }

    // What the backend's answers become

    func testAFacetShowsItsNamedValuesAndWhichAreChosen() {
        let facet = SearchFacet.described(
            property: "color",
            values: [(value: "White", count: 5), (value: "Blue", count: nil), (value: nil, count: 3), (value: "", count: 1)],
            chosen: ["Blue"]
        )

        XCTAssertEqual(facet?.property, "color")
        XCTAssertEqual(facet?.values, [
            FacetValue(value: "White", count: 5, selected: false),
            FacetValue(value: "Blue", count: 0, selected: true),
        ])
    }

    func testAFacetWithoutANameOrValuesIsLeftOut() {
        XCTAssertNil(SearchFacet.described(property: nil, values: [(value: "White", count: 5)], chosen: []))
        XCTAssertNil(SearchFacet.described(property: "", values: [(value: "White", count: 5)], chosen: []))
        XCTAssertNil(SearchFacet.described(property: "size", values: [], chosen: []))
    }

    func testResultsWithoutATotalCountTheirProducts() {
        XCTAssertEqual(FacetedResults(query: "shirt", products: [shirt], facets: [], total: nil, instanceId: nil).total, 1)
        XCTAssertEqual(FacetedResults(query: "shirt", products: [shirt], facets: [], total: 37, instanceId: nil).total, 37)
    }

    /// What a tapped result has to name, from the backend's own rule: frodo
    /// counts a search click only for "product" (a result of a query) or
    /// "bs_product" (a product shown before any query), not for the search
    /// campaign's id (frodo SearchAnalyticsService.processInteraction).
    func testATappedResultNamesTheKindOfResultNotTheCampaign() {
        XCTAssertEqual(InstantResults.clickInstance(campaignId: "SEARCH", query: "shirt"), "product")
        XCTAssertEqual(InstantResults.clickInstance(campaignId: "BEFORE_SEARCH", query: ""), "bs_product")
        // A query shorter than the account's minimum is answered as "before search".
        XCTAssertEqual(InstantResults.clickInstance(campaignId: "BEFORE_SEARCH", query: "sh"), "bs_product")
        // Without a campaign in the answer, the query decides.
        XCTAssertEqual(InstantResults.clickInstance(campaignId: nil, query: "shirt"), "product")
        XCTAssertEqual(InstantResults.clickInstance(campaignId: nil, query: " "), "bs_product")
    }

    func testABlankCampaignAndBlankLastSearchesAreTreatedAsMissing() {
        let results = InstantResults(query: "", products: [], lastSearches: ["linen", " ", ""], instanceId: "")

        XCTAssertEqual(results.lastSearches, ["linen"])
        XCTAssertNil(results.instanceId)
        XCTAssertNil(FacetedResults(query: "q", products: [], facets: [], total: nil, instanceId: "").instanceId)
    }
}
