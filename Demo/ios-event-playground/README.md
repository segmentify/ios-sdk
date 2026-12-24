# iOS Event Playground

SwiftUI demo app for manually exercising the Segmentify iOS SDK, mirroring the React Native Expo Event Playground.

## Setup

1. Open `Demo/ios-event-playground/ios-event-playground.xcodeproj` in Xcode.
2. Select an iPhone simulator or device.
3. For push tests, use the bundled `GoogleService-Info.plist` from `Demo/native-push-app` (bundle ID: `com.segmentify.push.native-push-app`).
4. Run the app.

The project links the **local** Segmentify package at the repository root (`../..`), so CDP APIs on your current branch are used immediately.

Minimum deployment target: **iOS 15**

## Configuration

The app uses the Segmentify Playground account, the same one as the Android demo (`Configuration/SegmentifyPushConfiguration.swift`):

- Events: `https://per2.segmentify.com`
- Push: `https://psh2.segmentify.com`
- Domain: `playground.segmentify.com`
- API key: `6ad184bc-1561-432c-9422-fc862a8ee59a`

These are production endpoints: what the app sends is real traffic on that account.

Push uses the Firebase project `segmentify-playground` (`GoogleService-Info.plist`), which is the project the playground account's push settings name, with the bundle id of `Demo/native-push-app`. Two things are still missing before a notification can arrive: an APNs auth key in that Firebase project, and the account's "Mobile & App" push settings in the panel.

## Shop

Home, category, product, basket, checkout and order placed. Products come from recommendation responses (the SDK has no call that lists a catalog), so a screen whose page has no active campaign on the account says so and stays empty. Each step sends the events of the shared screen list; nothing is asked for and nothing is charged at checkout.

## Search

The Search tab is the search box: last searches and popular products when it is empty, results while typing. Submitting a query opens its results page with sorting and filters. Both need a search campaign on the account and say so when nothing comes back.

## Account

The Account tab registers or signs in a made-up user: there are no real accounts and no password, and what is typed goes to the playground account. Each step sends the user event and the CDP event (register, login and identify, update, logout). "Consent and subscriptions" has a switch per channel; a switch subscribes or unsubscribes the user and sends the consents as user traits. SMS, WhatsApp and call need a phone number on the profile.

## Coupons

Account → Coupons shows the engagement campaigns linked to a coupon pool (scratch card, wheel of fortune, countdown) that came with event responses, newest first. The app registers `couponCampaignHandler` at launch, right after configuring the SDK, so any event can bring one: open the Home tab, then the Coupons screen.

The list stays empty until the playground account has a pool-linked engagement campaign active (an engagement campaign with a coupon pool, and coupons left in the pool). Each campaign shows its instance id and type, never its claim token, and a Play button that claims the coupon once (the token is single-use):

- WIN: the code, the coupon's text, its expiry, a link when the campaign has a coupon page, and "Copy code" (`copyCouponCode`),
- LOSE: "No luck this time",
- UNAVAILABLE: the SDK's fallback text ("Offer not available").

The call log shows the claim and its result only; neither the token nor the code is written to it.

## Push

"Push notifications" under the Account tab shows whether notifications are allowed, the device's token, whether the subscription was sent, and the last notification. The subscription is sent once notifications are allowed and Firebase has given the device a token. A notification that arrives is reported as viewed, a tapped one as clicked, and its link is opened when it is one of the app's own: `velamarket://category/<name>` or `velamarket://product/<id>` (a product only if a recommendation has already brought it; the SDK cannot look a product up by its id). "Try a link" opens such a link without sending anything.

Buttons on notifications are not set up in this app: it does not register the `segmentify_1` / `segmentify_2` categories and does not call `enablePushActions`.

## Engagement and the event playground

Both open from Account. Engagement is a placeholder: the SDK does not show engagement campaigns yet (SFY-28800), and the screen says so. The event playground is the earlier playground of this app: it runs single SDK events and shows what was sent.

## Developer drawer

The "Developer" button opens what a tester needs without a proxy:

- the user id and session id, and "Start over as a new user" (`SegmentifyManager.resetIdentity()`),
- every HTTP request of the SDK with each retry as its own row; a row opens to what was sent and what came back,
- the SDK calls the screens made and what their callbacks reported.

## Tests

The demo's own logic lives in the `DemoKit` package next to the project:

```
swift test --package-path Demo/ios-event-playground/DemoKit
```

## Features

- Grouped event buttons (Page view, Interaction, Product, Search, Basket, Checkout, User, CDP, Push, Email, SMS)
- Event inspector with payload, response summary, user ID, and session ID
- Copy user ID to clipboard
- Firebase push subscribe + push interaction events
- Initial Home Page view on launch

## SDK gaps

These RN playground events are intentionally omitted because the iOS SDK has no equivalent API yet:

- Favorite add/remove/view
- Basket clear
- Legacy USER Identify (use CDP Identify User instead)

## Build from CLI

```bash
xcodebuild build \
  -project Demo/ios-event-playground/ios-event-playground.xcodeproj \
  -scheme ios-event-playground \
  -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.6'
```
