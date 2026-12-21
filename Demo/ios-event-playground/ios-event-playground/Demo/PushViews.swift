import DemoKit
import SwiftUI
import UIKit
import UserNotifications

/// Screen 11: whether notifications are allowed, the device's token, whether
/// the subscription was sent, the last notification, and a link to try.
struct PushView: View {
    @ObservedObject private var push = Sdk.push
    @State private var problem: String?
    @State private var link = linkScheme + "category/Home"

    var body: some View {
        List {
            Section(header: Text("Permission")) {
                switch push.permission {
                case .granted: Text("Notifications are allowed.")
                case .denied: Text("Notifications are not allowed. Allow them in the Settings of this app.")
                case .notAsked: Text("The app has not asked yet.")
                }
                if push.permission != .granted {
                    Button("Allow notifications") { PushSystem.askForPermission() }
                }
            }
            Section(header: Text("Device token"), footer: Text("The token Firebase gave this device. On the simulator, and without an APNs key in the Firebase project, there is none.")) {
                Text(push.token ?? "The device has no token yet.")
                    .font(.footnote)
                    .textSelection(.enabled)
            }
            Section(header: Text("Subscription")) {
                if push.registeredToken == nil {
                    Text("Not sent yet. It is sent once notifications are allowed and the device has a token.")
                } else if push.registeredToken == push.token {
                    Text("Sent with this token.")
                } else {
                    Text("Sent with an earlier token.")
                }
                Button("Send subscription again") { problem = push.registerAgain() }
                if let problem = problem {
                    Text(problem).foregroundColor(.red)
                }
            }
            Section(header: Text("Last notification")) {
                if let last = push.last {
                    Text(last.title.isEmpty ? "(no title)" : last.title).font(.headline)
                    if !last.message.isEmpty {
                        Text(last.message)
                    }
                    Text("Campaign: \(last.campaign ?? "none, so its view and click cannot be reported")").font(.footnote)
                    Text("Link: \(last.link ?? "none")").font(.footnote)
                    if !last.buttons.isEmpty {
                        Text("Buttons: " + last.buttons.map(\.title).joined(separator: ", ")).font(.footnote)
                    }
                } else {
                    Text("None since the app was started.")
                }
            }
            Section(
                header: Text("Try a link"),
                footer: Text("Opens a screen as a tapped notification would, without sending anything. The app opens \(linkScheme)category/<name> and \(linkScheme)product/<id>.")
            ) {
                TextField("Link", text: $link)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                Button("Open link") { push.follow(link) }
                if let note = push.note {
                    Text(note).foregroundColor(.red)
                }
            }
        }
        .navigationTitle("Push")
    }
}

/// What only the system can do for the push flow: read and ask for the permission.
enum PushSystem {
    /// Tells the push flow what the user decided earlier; a user who was never asked stays "not asked".
    static func readPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral: Sdk.push.permissionIs(granted: true)
                case .denied: Sdk.push.permissionIs(granted: false)
                default: break
                }
            }
        }
    }

    static func askForPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            DispatchQueue.main.async {
                Sdk.push.permissionIs(granted: granted)
                if granted {
                    UIApplication.shared.registerForRemoteNotifications()
                }
            }
        }
    }
}
