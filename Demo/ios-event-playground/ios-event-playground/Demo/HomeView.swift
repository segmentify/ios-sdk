import DemoKit
import SwiftUI

/// Screen 1: the categories, then one product row per recommendation campaign of the home page.
struct HomeView: View {
    @State private var rows: [ProductRow]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Sdk.categories, id: \.self) { category in
                            NavigationLink(destination: CategoryView(category: category)) {
                                Text(category)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .overlay(Capsule().stroke(Color.accentColor))
                            }
                        }
                    }
                }
                RowsView(
                    rows: rows,
                    waiting: "Asking for the home page's recommendations…",
                    empty: "No recommendations came back. The home page needs an active recommendation campaign on this account; the Developer drawer shows the call."
                )
            }
            .padding(16)
        }
        // Every time the screen appears, also when coming back to it: a page view, as on the web.
        .onAppear { Sdk.shop.openPage("Home Page") { rows = $0 } }
    }
}
