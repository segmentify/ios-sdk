import DemoKit
import SwiftUI

/// The demo app's four tabs, in the order both platforms show them.
struct DemoRootView: View {
    @State private var isDeveloperDrawerOpen = false
    @ObservedObject private var basket = Sdk.shop.basket
    @ObservedObject private var push = Sdk.push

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
        // A tapped notification's link: its screen comes up over whatever is shown.
        .sheet(item: Binding(get: { push.open }, set: { if $0 == nil { push.opened() } })) { target in
            LinkedScreen(target: target) { push.opened() }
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

/// The screen a notification's link names, with a way back.
private struct LinkedScreen: View {
    let target: LinkTarget
    let onDone: () -> Void

    var body: some View {
        NavigationView {
            Group {
                switch target {
                case .category(let name):
                    CategoryView(category: name)
                case .product(let id):
                    if let product = Sdk.shop.loadedProduct(id) {
                        ProductView(product: product, from: nil)
                    } else {
                        Text("Product \(id) is not loaded.")
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done", action: onDone)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}
