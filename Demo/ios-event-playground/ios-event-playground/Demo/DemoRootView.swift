import DemoKit
import SwiftUI

/// The demo app's four tabs, in the order both platforms show them.
struct DemoRootView: View {
    @State private var isDeveloperDrawerOpen = false
    @ObservedObject private var basket = Sdk.shop.basket

    var body: some View {
        TabView {
            tab("Home", systemImage: "house") { HomeView() }
            tab("Search", systemImage: "magnifyingglass") {
                ComingView(title: "Search", what: "Search box and faceted results arrive in step 3.")
            }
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

/// A tab whose screens are built in a later step of SFY-28798.
struct ComingView: View {
    let title: String
    let what: String

    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.title2.weight(.semibold))
            Text(what).multilineTextAlignment(.center).foregroundColor(.secondary)
        }
        .padding(24)
    }
}

/// Step 1: the account tab leads to the event playground, which was this app's
/// only screen before. Sign in, consent and push arrive in step 4.
struct AccountView: View {
    var body: some View {
        List {
            Section(footer: Text("Sign in, consent and push arrive in step 4.")) {
                NavigationLink("Event playground") { ContentView() }
            }
        }
    }
}
