import SwiftUI

@main
struct ios_event_playgroundApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            DemoRootView()
        }
    }
}
