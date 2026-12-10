import DemoKit
import SwiftUI

/// Screen 7: the search box. Opened, it shows last searches and popular
/// products; while typing, the results for what was typed.
struct SearchView: View {
    @State private var query = ""
    @State private var results: InstantResults?
    @State private var forgotten: Set<String> = []
    @State private var submitted: String?

    /// How long the visitor must pause before a typed query is searched.
    private static let typingPause: UInt64 = 300_000_000

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Search products", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.search)
                    .disableAutocorrection(true)
                    .onSubmit(submit)
                if let results = results {
                    shown(results)
                } else {
                    Text("Asking…").foregroundColor(.secondary)
                }
            }
            .padding(16)
        }
        // The empty query is sent at once, also every time the tab appears; a
        // typed one waits for a pause. A new keystroke cancels the wait.
        .task(id: query) {
            if query.isEmpty {
                Sdk.search.focused { results = $0 }
            } else {
                try? await Task.sleep(nanoseconds: SearchView.typingPause)
                if !Task.isCancelled {
                    Sdk.search.typed(query) { results = $0 }
                }
            }
        }
        .background(
            NavigationLink(
                destination: SearchResultsView(query: submitted ?? ""),
                isActive: Binding(get: { submitted != nil }, set: { if !$0 { submitted = nil } })
            ) { EmptyView() }.hidden()
        )
    }

    private func submit() {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            submitted = trimmed
        }
    }

    @ViewBuilder
    private func shown(_ results: InstantResults) -> some View {
        let lastSearches = results.lastSearches.filter { !forgotten.contains($0) }
        if results.query.isEmpty, !lastSearches.isEmpty {
            Text("Your last searches").font(.headline)
            ForEach(lastSearches, id: \.self) { keyword in
                HStack {
                    Button(keyword) { query = keyword }
                    Spacer()
                    Button("Forget") {
                        Sdk.search.forget(keyword)
                        forgotten.insert(keyword)
                    }
                }
            }
        }
        Text(results.query.isEmpty ? "Popular products" : "Results for \"\(results.query)\"").font(.headline)
        if results.products.isEmpty {
            Text(results.query.isEmpty
                ? "Nothing came back. The search box needs an active search campaign on this account; the Developer drawer shows the call."
                : "No products found.")
                .foregroundColor(.secondary)
        }
        ForEach(results.products) { product in
            SearchResultLine(product: product, instanceId: results.instanceId)
            Divider()
        }
        if !results.query.isEmpty {
            Button("See all results") { submitted = results.query }
        }
    }
}

/// Screen 8: the results page of a submitted query, with its sorting and
/// filters. Changing either asks again.
struct SearchResultsView: View {
    let query: String
    @State private var page: ResultsPage?
    @State private var results: FacetedResults?
    @State private var sort = Sort.smart

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let results = results {
                    Text("\(results.total) results for \"\(results.query)\"").font(.headline)
                    chips(Sort.allCases.map { (id: $0.id, title: $0.title, selected: $0 == sort) }) { id in
                        guard let chosen = Sort(rawValue: id) else { return }
                        sort = chosen
                        page?.sortBy(chosen) { self.results = $0 }
                    }
                    ForEach(results.facets) { facet in
                        Text(facet.property).font(.subheadline.weight(.semibold))
                        chips(facet.values.map { (id: $0.value, title: "\($0.value) (\($0.count))", selected: $0.selected) }) { value in
                            page?.toggle(facet: facet.property, value: value) { self.results = $0 }
                        }
                    }
                    if results.products.isEmpty {
                        Text("No products found. The results page needs an active faceted search campaign on this account; the Developer drawer shows the call.")
                            .foregroundColor(.secondary)
                    }
                    ForEach(results.products) { product in
                        SearchResultLine(product: product, instanceId: results.instanceId)
                        Divider()
                    }
                } else {
                    Text("Asking for the results of \"\(query)\"…").foregroundColor(.secondary)
                }
            }
            .padding(16)
        }
        .navigationTitle("Search")
        .onAppear {
            // Once per page: coming back from a product keeps the filters.
            if page == nil {
                let opened = Sdk.search.results(for: query)
                page = opened
                opened.load { results = $0 }
            }
        }
    }

    /// A row of choices, the chosen ones filled.
    private func chips(_ items: [(id: String, title: String, selected: Bool)], onTap: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.id) { item in
                    Button(item.title) { onTap(item.id) }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundColor(item.selected ? .white : .accentColor)
                        .background(Capsule().fill(item.selected ? Color.accentColor : Color.clear))
                        .overlay(Capsule().stroke(Color.accentColor))
                }
            }
        }
    }
}

/// A search result as one line of a list. Tapping it reports the click to the
/// search campaign and opens the product.
private struct SearchResultLine: View {
    let product: Product
    let instanceId: String?
    @State private var open = false

    var body: some View {
        Button {
            Sdk.search.resultTapped(instanceId: instanceId, product: product)
            open = true
        } label: {
            HStack(spacing: 12) {
                ProductImage(product: product).frame(width: 56, height: 56).clipped()
                VStack(alignment: .leading) {
                    Text(product.name)
                    Text(product.priceText).font(.footnote).foregroundColor(.secondary)
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .background(
            NavigationLink(destination: ProductView(product: product, from: nil), isActive: $open) { EmptyView() }.hidden()
        )
    }
}
