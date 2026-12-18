# Segmentify iOS SDK
Segmentify  SDK for sending events and rendering recommendations for iOS based devices

> **Supports iOS 13 and higher devices.**

> **Current Version 1.7.0**

## Documentation

The full documentation (installation, events, recommendations, search, push notifications and troubleshooting) is at [ios-sdk-docs.segmentify.com](https://ios-sdk-docs.segmentify.com/). Its source is in the [`docs/`](docs/) folder of this repository.

## Installation and Usage
You can directly use Swift Package Manager to add and use Segmentify in your project. 
To learn more about how to integrate Segmentify iOS SDK to your application, please check [Integration Guide](https://www.segmentify.com/dev/integration_ios/).

## Installation - Legacy

You can install Segmentify iOS SDK to your application by using [Pod Module](https://cocoapods.org/?q=segmentify).

Please add following line to your Podfile:

```ruby
pod "Segmentify"
```

## Usage - Legacy

To learn more about how to integrate Segmentify iOS SDK to your application, please check [Integration Guide](https://www.segmentify.com/dev/integration_ios/).

For other integrations you can check [Master Integration](https://www.segmentify.com/dev/) guide too.

Inside your Xcode project's root folder run the following commands.
 
- Run ```pod init``` to create an empty pod file
- Run ```pod install``` to add Cocoapods to your project
- Run open ```YourProject.xcworkspace``` to your new Xcode project's workspace.

## License

Segmentify iOS SDK is available under the BSD-2 license.
Please check LICENSE file to learn more about details.




## Push Permission Updates 1.4.2

1.4.2 update includes auto userId for pushNotification request. It means if you are standalone push user you do NOT require to assign user id to `SegmentifyManager.sharedManager().sendNotification(segmentifyObject: obj)` anymore.

Good Luck!


## Push & User Updates 1.4.3

1.4.3 update changes user events in the background. This is a completely internal and will not effect sdk users. Also productId parameter has been removed from push interaction event. 

## Error handling

The event methods that take a `callback` answer a failed request with an empty result. To be told about the failure, use the variant with `onError`. Exactly one of the two closures is called, on the main queue.

```swift
let page = PageModel()
page.category = "Home Page"

SegmentifyManager.sharedManager().sendPageView(segmentifyObject: page, callback: { recommendations in
    // show the recommendations
}, onError: { error in
    // error.message          what went wrong, for logs
    // error.httpStatus       HTTP status when the server answered with an error
    // error.statusCode       the backend's reason when it refused the request, e.g. "NO_SESSIONID"
    // error.underlyingError  the transport error, e.g. no network
})
```

`SegmentifyError` has a public initialiser, so a test of your app can create one to simulate a failure.

Available for `sendPageView`, `sendProductView`, `sendCustomEvent`, `sendViewBasket`, `sendCustomerInformation`, `sendPaymentInformation`, `sendPurchase`, `sendSearchPageView` and `sendFacetedSearchPageView`, each with a `segmentifyObject`. The existing methods are unchanged.

## Logging

The SDK writes no log lines unless you turn logging on. Requests and responses contain your users' e-mail addresses, phone numbers and ids, so turn it on only in debug builds:

```swift
#if DEBUG
_ = SegmentifyManager.logStatus(isVisible: true)
#endif
```

Before this release logging was on by default. Integration mistakes such as a missing `category` are logged too, so keep logging on while you integrate.

## Search

**The search box** (`sendSearchPageView`). The answer's `campaign?.instanceId` says which campaign answered: `BEFORE_SEARCH` for an empty or too-short query (last searches, popular products) and `SEARCH` for the results of a query. The SDK reports the impression and the widget view of every answer itself, for that campaign; an app must not send them again. An answer without a campaign reports none.

**A tapped result** (`sendSearchClickView(instanceId:interactionId:)`, with the product id as `interactionId`). The backend counts a search click only for these values of `instanceId`:

| What was tapped | `instanceId` |
|---|---|
| A result of a query in the search box | `product` |
| A product shown before any query | `bs_product` |
| A result on the results page | the faceted answer's `instanceId` |

The campaign's own id (`SEARCH`, `BEFORE_SEARCH`) is not counted as a click.

**The results page** (`sendFacetedSearchPageView`). Set `trigger` on `SearchFacetPageModel` to what made the app ask:

| `trigger` | When |
|---|---|
| `keyword` (default) | A new search |
| `filter` | The visitor changed a filter |
| `order` | The visitor changed the sorting |
| `page` | Another page of the same results |

The search Insights tables (Popular, No Result, Most Valuable Products) count new searches only: a search sent as `filter` or `page` is left out of them. An app that never sets `trigger` has its filter changes and further pages counted as new searches.

## Seeing the SDK's requests

For a request log in a test build, the SDK can tell the app about every HTTP request it makes (events, key requests, push), once the request has ended:

```swift
#if DEBUG
SegmentifyManager.setRequestObserver { record in
    print(record.method, record.url, record.httpStatus ?? 0, "\(record.durationMillis) ms")
}
#endif
```

- The observer is called on a background queue.
- It is called once per attempt: an event that is sent again after a failure is reported for every attempt.
- A request that got no answer has `httpStatus == nil` and its reason in `error`.
- The record holds what was sent and received as it is, including the user's e-mail, phone and ids and the api key in the URL. Only coupon claim tokens are masked as `<redacted>`, and a coupon claim is reported without its bodies. Do not ship an observer that stores or uploads it.
- A coupon claim is reported without its bodies (`requestBody` and `responseBody` are nil): they carry the claim token and the coupon code.
- `SegmentifyManager.setRequestObserver(nil)` removes the observer.

## Coupon claim

Engagement campaigns linked to a coupon pool (scratch card, wheel of fortune, countdown) come with the response of any event. The SDK hands them to your handler; your app shows the campaign and claims the coupon when the user plays.

```swift
let manager = SegmentifyManager.sharedManager()

// Called on the main queue, once per event response with at least one coupon campaign.
manager.couponCampaignHandler = { campaigns in
    for campaign in campaigns {
        // campaign.instanceId, campaign.type (e.g. "POP_UP_BANNER_COUNTDOWN"), campaign.claimToken
        showCampaign(campaign)
    }
}

// When the user plays the campaign:
manager.claimCoupon(token: campaign.claimToken, instanceId: campaign.instanceId) { result in
    switch result.result {
    case ClaimCouponResult.win:
        // result.code, result.sliceId, result.couponUrl, result.description,
        // result.expiresAt (milliseconds since 1970)
        showCoupon(result)
    case ClaimCouponResult.lose:
        showTryAgainNextTime()
    default: // ClaimCouponResult.unavailable
        showMessage(result.fallbackText ?? ClaimCouponResult.offerNotAvailableText) // "Offer not available"
    }
}

// The "copy code" button:
manager.copyCouponCode(code)
```

- The completion is called exactly once, on the main queue.
- The claim is sent with the user id and session id of the events. An expired token is exchanged once for a new one and the claim is made again; anything that goes wrong (no session, no connection, an answer the SDK does not understand) answers `UNAVAILABLE`, whose `fallbackText` is "Offer not available".
- The backend accepts a claim only from the origin the token was issued for: the `subDomain` given to `SegmentifyManager.config` must be one of the account's domains.
- The claim token and the coupon code are as good as the coupon. The SDK never logs them, and printing a `CouponCampaign` or a `ClaimCouponResult` shows neither; do not log or store them in your app.
- Without a `subDomain` the claim is not sent and answers `UNAVAILABLE`.

In the demo app (`Demo/ios-event-playground`), Account → Coupons lists the coupon campaigns the event responses brought, with a Play button, the won coupon and "Copy code". See its README's "Coupons" section.

## Starting over as a new user

```swift
SegmentifyManager.resetIdentity()
```

forgets the stored user id and session id, so the SDK asks for new ones and the next events belong to a new, unknown user. It also forgets the banners the user clicked, the push campaign that brought them in and the profile last sent with `identityUser`. Use it for "sign out and start over", and in test builds.
