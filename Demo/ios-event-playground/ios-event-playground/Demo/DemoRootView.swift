import DemoKit
import SwiftUI

/// The demo app's four tabs, in the order both platforms show them.
struct DemoRootView: View {
    @State private var isDeveloperDrawerOpen = false
    @ObservedObject private var basket = Sdk.shop.basket

    var body: some View {
        TabView {
            tab("Home", systemImage: "house") { HomeView() }
            tab("Search", systemImage: "magnifyingglass") { SearchView() }
            tab("Basket", systemImage: "cart") { BasketView() }
                .badge(basket.count)
            tab("Account", systemImage: "person") { AccountView() }
        }
        .sheet(isPresented: $isDeveloperDrawerOpen) {
            DeveloperDrawerView()
        }
    }

    /// One tab: its screen in a navigation stack, with the Developer button on every screen.
    private func tab<Content: View>(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        NavigationView {
            content()
                .navigationTitle("Vela Market")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Developer") { isDeveloperDrawerOpen = true }
                    }
                }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .tabItem { Label(title, systemImage: systemImage) }
    }
}
