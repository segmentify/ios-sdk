import DemoKit
import SwiftUI

/// What the SDK was asked to do and what it answered, for a tester without a proxy.
struct DeveloperDrawerView: View {
    @ObservedObject private var log = Sdk.log
    @ObservedObject private var requests = Sdk.requests
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // Read on every redraw: the SDK's storage does not announce changes,
        // and the logs above redraw this view whenever a request ends.
        let identity = SegmentifyIdentityReader.currentIdentity()
        NavigationView {
            List {
                Section(header: Text("Ids")) {
                    field("User id", identity.userId)
                    field("Session id", identity.sessionId)
                    Button("Start over as a new user") { Sdk.startOver() }
                }
                Section(header: Text("Account")) {
                    field("API key", SegmentifyPushConfiguration.apiKey)
                    field("Domain", SegmentifyPushConfiguration.subDomain)
                    field("Events", SegmentifyPushConfiguration.dataCenterUrl)
                    field("Push", SegmentifyPushConfiguration.pushDataCenterUrl)
                }
                Section(header: Text("HTTP requests (\(requests.requests.count))")) {
                    if requests.requests.isEmpty {
                        Text("No requests yet.").foregroundColor(.secondary)
                    }
                    ForEach(requests.requests) { request in
                        DisclosureGroup {
                            field("Sent", HttpRequest.shown(request.requestBody))
                            field("Received", HttpRequest.shown(request.responseBody ?? request.error))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(request.title)
                                Text(request.summary).font(.footnote).foregroundColor(.secondary)
                            }
                        }
                    }
                }
                Section(header: Text("SDK calls (\(log.calls.count))")) {
                    if log.calls.isEmpty {
                        Text("No SDK calls yet.").foregroundColor(.secondary)
                    }
                    ForEach(log.calls) { call in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(call.title)
                            Text(call.statusLine).font(.footnote).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Developer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Clear") {
                        log.clear()
                        requests.clear()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    /// A value the tester can copy with a long press.
    private func field(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.footnote).foregroundColor(.secondary)
            Text(value).font(.callout).textSelection(.enabled)
        }
    }
}
