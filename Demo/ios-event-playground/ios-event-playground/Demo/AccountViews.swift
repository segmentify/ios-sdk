import DemoKit
import SwiftUI

/// Screen 9: register or sign in; once signed in, the profile, sign out and what sits under Account.
struct AccountView: View {
    @ObservedObject private var account = Sdk.account

    var body: some View {
        List {
            if let profile = account.profile {
                // A new identity for every stored profile, so the fields start again from what was saved.
                SignedInSections(account: account, profile: profile)
                    .id("\(profile.email)|\(profile.fullName)|\(profile.phone)")
            } else {
                SignedOutSections(account: account)
            }
            Section {
                NavigationLink("Consent and subscriptions") { ConsentView() }
                NavigationLink("Coupons") { CouponsView() }
                NavigationLink("Push notifications") { PushView() }
                NavigationLink("Engagement") { EngagementView() }
                NavigationLink("Event playground") { ContentView() }
            }
        }
    }
}

private struct SignedOutSections: View {
    let account: Account
    @State private var email = ""
    @State private var fullName = ""
    @State private var phone = ""
    @State private var problem: String?

    var body: some View {
        Section(
            header: Text("Account"),
            footer: Text("This is a demo: there are no real accounts and no password. Whatever you type is sent to the playground account, so do not use a real address or number. Sign in uses the e-mail only.")
        ) {
            TextField("E-mail", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
            TextField("Full name (to register)", text: $fullName)
            TextField("Phone (to register)", text: $phone)
                .keyboardType(.phonePad)
            if let problem = problem {
                Text(problem).foregroundColor(.red)
            }
            Button("Register") { problem = account.register(email: email, fullName: fullName, phone: phone) }
            Button("Sign in") { problem = account.signIn(email: email) }
        }
    }
}

private struct SignedInSections: View {
    let account: Account
    let profile: Profile
    @State private var fullName: String
    @State private var phone: String

    init(account: Account, profile: Profile) {
        self.account = account
        self.profile = profile
        _fullName = State(initialValue: profile.fullName)
        _phone = State(initialValue: profile.phone)
    }

    var body: some View {
        Section(
            header: Text("Signed in"),
            footer: Text("A new phone number turns off the SMS, WhatsApp and call consents given for the old one.")
        ) {
            Text(profile.email)
            TextField("Full name", text: $fullName)
            TextField("Phone", text: $phone)
                .keyboardType(.phonePad)
            Button("Save profile") { account.update(fullName: fullName, phone: phone) }
            Button("Sign out", role: .destructive) { account.signOut() }
        }
    }
}

/// Screen 10: one switch per channel. A switch that cannot be used says why.
struct ConsentView: View {
    @ObservedObject private var account = Sdk.account

    var body: some View {
        List {
            if account.profile == nil {
                Text("Sign in first: a consent belongs to a user's e-mail address or phone number.")
            } else {
                Section(footer: Text("Each switch subscribes or unsubscribes the signed-in user on that channel, and sends the consents as user traits.")) {
                    ForEach(ConsentChannel.allCases) { channel in
                        let problem = account.problem(with: channel)
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(channel.title, isOn: Binding(
                                get: { account.consents[channel] ?? false },
                                set: { account.setConsent(channel, on: $0) }
                            ))
                            .disabled(problem != nil)
                            if let problem = problem {
                                Text(problem).font(.footnote).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Consent")
    }
}
