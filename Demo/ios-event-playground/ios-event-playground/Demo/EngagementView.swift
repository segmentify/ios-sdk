import SwiftUI

/// Screen 12: where engagement campaigns will be shown. The SDKs do not render
/// them yet (SFY-28800), so the screen says so instead of showing something
/// that looks like a campaign.
struct EngagementView: View {
    var body: some View {
        List {
            Section(
                footer: Text("Nothing is sent from here: the events of the shop, the search and the account are what an engagement campaign is chosen by.")
            ) {
                Text("Pop-ups, banners and other engagement campaigns are not shown by the app SDKs yet. This screen will show them once they are (SFY-28800).")
            }
        }
        .navigationTitle("Engagement")
    }
}
