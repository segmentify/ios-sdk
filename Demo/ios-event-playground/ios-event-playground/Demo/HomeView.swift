import Segmentify
import SwiftUI

/// Step 1 of the demo: proves the SDK is configured for the playground
/// account by listing what the home page's recommendations return. The real
/// home screen (banners, product rows) replaces this list in step 2.
struct HomeView: View {
    @State private var recommendations: [RecommendationModel]?

    var body: some View {
        List {
            if let recommendations = recommendations {
                if recommendations.isEmpty {
                    Text("No recommendations came back. The home page needs an active recommendation campaign on this account; the Developer drawer shows the call.")
                        .foregroundColor(.secondary)
                }
                ForEach(Array(recommendations.enumerated()), id: \.offset) { _, recommendation in
                    Section(header: Text(title(of: recommendation))) {
                        ForEach(Array((recommendation.products ?? []).enumerated()), id: \.offset) { _, product in
                            Text("\(product.name ?? "") · \(price(of: product))")
                        }
                    }
                }
            } else {
                Text("Asking for the home page's recommendations…").foregroundColor(.secondary)
            }
        }
        .onAppear {
            Sdk.pageView("Home Page") { recommendations = $0 }
        }
    }

    private func title(of recommendation: RecommendationModel) -> String {
        let title = recommendation.notificationTitle ?? ""
        return title.isEmpty ? "(no title)" : title
    }

    private func price(of product: ProductRecommendationModel) -> String {
        product.priceText ?? product.price?.stringValue ?? ""
    }
}
