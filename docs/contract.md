# Event and response contract

The contract between this SDK and Segmentify's event endpoint, taken from the backend code. It is the source for the typed request and response models of the Swift and Kotlin SDKs (SFY-28804, SFY-28805).

- Jira: [SFY-28803](https://segmentify.atlassian.net/browse/SFY-28803)
- Sources, read on 30 November 2026 at the `dev` branches:
  - **gandalf** `EventController`, `CampaignExecutorService`, `EngagementExecutor`, `ResponseHelper`, `UserResponse`, `docs/technical/request-lifecycle.md`, `recommend-products.md`, `search.md`.
  - **commons** `model/event/*` (the request types), `enumeration/*` (the step values), `model/engagement/*` (the engagement types), `model/product/Product`.
  - **sauron** saves engagements as the same commons `Engagement` classes (`analytics/model/CampaignListResponse` imports them), so the shape the panel saves is the shape gandalf returns.
- Fixtures: `Tests/Fixtures/contract/*.json`, checked by `Tests/ContractFixturesTests.swift`. They are written from the source above, **not recorded** from a live response. Each one says so in its `_comment` field.

Where production differs from `dev`, the difference is noted with the release that brings it.

## 1. Request

```
POST {dataCenterUrl}/add/events/v1.json?apiKey={apiKey}
Content-Type: application/json
User-Agent: SegmentifySDK/<sdkVersion> (<sdk>; <iOS|Android> <osVersion>; <model>) <appId>/<appVersion>
Origin: <subdomain>

[ <event>, <event>, ... ]
```

- The body is a **JSON array** of events. Each event is one of the commons `Event` subclasses, chosen by its `name` field.
- From release v26.17.0 an unknown or missing `name` is read as a CDP custom event instead of failing; a blank `name` is still rejected.
- From release v26.17.0 the `User-Agent` header fills `device`, `os`, `osversion` and `userAgent` where the event does not carry them, and marks the request as a mobile one (never a bot). Events keep sending `device` and `os` (`ios` / `android`) as decided in SFY-28912.
- How this SDK writes the parts of the `User-Agent` header (SFY-29264):
  - The SDK version is sent without its leading `v` (`1.7.0`). `sdkVersion` in the event and registration bodies keeps it (`v1.7.0`).
  - Spaces inside a version become `_` (`14 15` is sent as `14_15`). `;`, `(`, `)` and non-ASCII characters are removed from every part, and `/` from the versions and the app id.
  - Longer values are cut: model at 50 characters, app id at 100, app version at 24 and OS version at 16. gandalf accepts a header of at most 256 characters (SFY-29265).
  - A missing SDK or OS version is sent as `unknown`; a missing model, app id or app version is left out.

### 1.1 Fields every event can carry (`commons Event`)

| JSON key | Type | Required | Notes |
|---|---|---|---|
| `name` | string | **yes** | Event type, see 1.2 |
| `userId` | string | **yes** | Not empty and not `"undefined"`, else the whole batch is rejected with `NO_USERID` |
| `sessionId` | string | **yes** | Same rule, `NO_SESSIONID` |
| `device` | string | no | Default `PC`. Mobile SDKs send `ios` or `android` (lower case). Campaigns match it upper-cased against their device list (`ANDROID`, `IOS`, `ALL`, …) |
| `os`, `osversion` | string | no | Note the lower-case `v` in `osversion` |
| `userAgent` | string | no | Bot check runs on it; empty means not a bot |
| `lang` | string | no | Upper-cased; default `EN`. Must be the account's main or an additional language, else `UNDEFINED_LANGUAGE` |
| `currency` | string | no | Upper-cased. Must be known to the account, else `UNDEFINED_CURRENCY` |
| `region` | string | no | Must be known to the account, else `UNDEFINED_REGION` |
| `pageUrl`, `referrer` | string | no | |
| `params` | map string → string | no | Free key/values; campaigns can read any key. Values must be strings |
| `recommendIds` | string[] | no | |
| `instanceId` | string | no | Runs only the campaign whose id starts with it |
| `testMode` | boolean | no | Default false. Needed to see campaigns in `TEST` status |
| `noProcess` | boolean | no | Default false. True: no campaigns run |
| `tryCount` | int | no | Default 0. Above 0: campaigns run but no response is returned |
| `nextPage` | boolean | no | Default false |
| `async` | boolean | no | Default **true**. False: no campaigns run, the event is only recorded |
| `bypassControlGroup` | boolean | no | Default false |
| `experiments` | map module → map | no | A/B assignments the client already has |
| `dnt` | boolean | no | Default false. Excluded from reporting |
| `dnp` | boolean | no | Default false. Do not personalise |
| `externalId` | string | no | |
| `sdkVersion` | string | no | Web SDK 2.x uses it to decide header parsing; send it |
| `eventId` | string | no | UUID, made by the SDK for each event and the same on every retry of it. From release v26.19.0 a basket or checkout event whose id was already seen for this account in the last 24 hours is dropped, whatever its step; a value that is not a UUID is ignored |

**Parsing rules** (commons `JsonParser`, used by `EventController`):

- Unknown keys are ignored (`FAIL_ON_UNKNOWN_PROPERTIES` is off). Both SDKs already send several, see the gap list.
- A value that does not fit its field fails the parse of the **whole body**, and gandalf answers `NO_EVENT` for every event in the call. Examples:
  - an unknown step value (`"Add"` instead of `"add"`);
  - `birthDate` in another format than `dd.MM.yyyy`;
  - an object where a string is expected, such as a nested value in `params`.
- Single values are accepted where a list is expected (`ACCEPT_SINGLE_VALUE_AS_ARRAY`).

### 1.2 Event types the mobile SDKs send

| `name` | commons class | Fields beyond 1.1 | Validation (`INVALID_EVENT` when it fails) |
|---|---|---|---|
| `PAGE_VIEW` | `PageView` | `category`, `subCategory`, `external` (map) | – |
| `PRODUCT_VIEW` | `ProductView` | `productId`, `title`, `url`, `mUrl`, `image`, `imageXS`/`S`/`M`/`L`/`XL`, `additionalImages`, `price`, `oldPrice`, `specialPrice`, `mainCategory`, `category`, `categories`, `inStock`, `stockCount`, `stockRatio`, `stockStatus`, `brand`, `gender`, `labels`, `sizes`, `allSizes`, `colors`, `badges`, `source`, `subSource`, `activeBanners`, `groupId`, `scoreCount`, `reviewCount`, `paramsList`, `iosDeepLink`, `androidDeepLink`, `lastUpdateTime`, `publishTime` | prices ≤ 9e9 and not NaN; `oldPrice ≤ price` drops `oldPrice`; `stockCount ≥ 0`; `stockRatio`/`stockStatus` in 0..100; `url` and `image` on the account's allowed domains (each check skipped for fields the account marks "no update") |
| `BASKET_OPERATIONS` | `BasketOperations` | `step` (`add`, `remove`, `clear`), `basketId`, `productId`, `quantity`, `price`, `size`, `instanceIds`, `activeBanners`, `title`, `image`, `url` | `quantity ≤ 1e6`; `price ≤ 9e9`, not NaN |
| `CHECKOUT` | `Checkout` | `step` (`view-basket`, `customer-info`, `payment-info`, `purchase`, `offline-purchase`), `basketId`, `orderNo`, `paymentType`, `totalPrice`, `productList` (see below), `activeBanners`, `cartUrl`, `totalDiscount`, `shipment`, `tax`, `discounts`, `coupon`, `channel`, `storeId`, `customerId` | `totalPrice ≤ 9e10`; per product `quantity ≤ 1e6`, `price ≤ 9e9` |
| `USER_OPERATIONS` | `UserOperations` | `step` (`signin`, `signup`, `signout`, `update`, `delete_last_search`, `subscribe`, `unsubscribe`, `iyspermissions`, `identify`), `username`, `phone`, `email`, `fullName`, `gender`, `birthDate` (**`dd.MM.yyyy`**), `segments`, `isLogin`, `isRegistered`, `memberSince`, `location`, `emailNtf`, `smsNtf`, `callNtf`, `whatsappNtf`, `lastSearchDeletedKeywords`, `external`, `source` | – |
| `CUSTOM_EVENT` | `Custom` | `type` | – |
| `INTERACTION` | `Interaction` | `type` (see below), `interactionId`; `instanceId` required | `instanceId` not empty and `type` one of the known values |
| `BANNER_OPERATIONS` | `BannerOperations` | `type` (`update`, `impression`, `click`, `reset-target`), `title`, `group`, `order`, `productId`, `category`, `brand`, `label` | – |
| `BANNER_GROUP_VIEW` | `BannerGroupView` | `group` | Returns a `sendBannerDetails` instruction instead of campaigns |
| `INTERNAL_BANNER_GROUP` | `InternalBannerGroup` | `group`, `banners[]` of `{title, order, image, urls[]}` | – |
| `SEARCH` | `Search` | `query`, `type` (`instant`, `faceted`, `suggest`; default `instant`), `trigger` (`keyword`, `filter`, `order`, `page`, `no_trigger`), `ordering` `{sort, page, size}`, `filters`, `service` (default `default`), `mode`, `dynamicFacets`, `count` | From release v26.17.0 only the **last** `SEARCH` event of a call runs |
| `USER_IDENTIFY`, `USER_LOGIN`, `USER_LOGOUT`, `USER_REGISTER`, `USER_TRAITS`, `USER_SUBSCRIBE`, `USER_UNSUBSCRIBE` | `cdp.*` | `properties` (`Payload`: `phone`, `email`, `username`, `source`, `gender`, `fullName`, `firstName`, `lastName`, `callConsent`, `emailConsent`, `whatsappConsent`, `smsConsent`, `custom`, `loginMethods`, `tags`, `tagsRemove`) | – |

`activeBanners` entries are `{group, title, order}` (commons `BannerBasic`).

`Checkout.productList[]` entries (`Checkout.Product`): `productId`, `quantity`, `price`, `size`, `category`, `title`, `brand`, `labels`, `image`, `url`, `params`, plus attribution lists the backend fills (`instanceIds`, `searchIds`, …). gandalf fills a blank `category`, `title`, `brand`, `labels`, `image` and `url` from the catalogue.

`INTERACTION.type` values (case-insensitive): `impression`, `click`, `offer`, `promotion`, `search`, `close`, `function_success`, `event_success`, `js_success`, `function_reject`, `event_reject`, `js_reject`, `widget-view`, `button-yes`, `yes-button`, `button-no`, `no-button`, `later`, `push-click`, `push`, `email-click`, `slider:arrow:left`, `slider:arrow:right`, `push-permission-impression`, `email`, `whatsapp`, `sms`.

### 1.3 Which events can return campaigns

| Campaign kind | Runs on |
|---|---|
| Recommendations (`responses`) | every event with `async` true, unless `noProcess` or `tryCount > 0` |
| Engagements (`campaigns`) | `PAGE_VIEW`, `CUSTOM_EVENT`, `INTERACTION`; social proof and "see all" also on `PRODUCT_VIEW` |
| Search (`search`, `suggests`) | `PAGE_VIEW` (search box initialisation) and `SEARCH` |

An engagement runs only if its device list contains `ALL` or the event's device upper-cased (`IOS`, `ANDROID`), its status, dates, frequency, filters and targeting allow it, and `tryCount` is 0.

## 2. Response

gandalf always answers **HTTP 200**. The outcome is in `statusCode`.

### 2.1 Rejected or failed call

```json
{ "timestamp": 1764496800000, "statusCode": "NO_USERID" }
```

`statusCode` values, in the order gandalf checks them:
- **Account:** `NO_API_KEY`, `NO_ACCOUNT`, `FAILED_ACCOUNT`, `ONHOLD_ACCOUNT`, `NO_DOMAIN_APIKEY_MATCH`.
- **Event:** `NO_EVENT`, `NO_USERID`, `NO_SESSIONID`, `BOT`, `UNDEFINED_LANGUAGE`, `UNDEFINED_CURRENCY`, `UNDEFINED_REGION`, `INVALID_EVENT`, `EXCLUDED_EVENT`.
- **Processing:** `TIMEOUT` (campaigns took more than 10 s), `ERROR`.

**One invalid event rejects the whole batch.** No other key is present, so a client must treat any `statusCode` other than `SUCCESS` as a failure of every event in the call.

### 2.2 Successful call

```json
{
  "statusCode": "SUCCESS",
  "timestamp": 1764496800000,
  "u": { "gm": "...", "ug": "ACTIVE" },
  "responses":  [[ ... ]],
  "campaigns":  [[ ... ]],
  "search":     [[ ... ]],
  "suggests":   [[ ... ]],
  "coupons":    [ ... ],
  "experiments": { "RECOMMENDATION": { "<abTestId>": "<assignedInstanceId>" } }
}
```

`responses`, `campaigns`, `search`, `suggests` and `coupons` have **one entry per event, in request order**. Index `i` answers event `i`.

| Key | Content |
|---|---|
| `u` | `UserResponse` of the last event's user: `gm` (global mode, deprecated), `ug` (user group, e.g. `ACTIVE` or `CONTROL`, only when set) |
| `responses[i]` | Recommendation template action results, see 2.3 |
| `campaigns[i]` | Engagements, social proof and push permission, see 2.4 |
| `search[i]` | Search results, see 2.5 |
| `suggests[i]` | Suggest results for a `SEARCH` event with `type: suggest` |
| `coupons[i]` | Coupons given to event `i` |
| `experiments` | A/B test assignments by module; send them back as the event's `experiments` |

### 2.3 `responses[i][j]`: template actions

Each item is `{ "type": <action>, "delayAction": <object or null>, "params": { ... } }`.

| `type` | Meaning |
|---|---|
| `recommendProducts` | Product recommendation |
| `recommendPromotion` | Promotion (banner) recommendation |
| `recommendKeyword` | Search keyword recommendation |
| `buildJourney` | Journey builder |
| `showPopup`, `giveCoupon`, `landingPage`, `jsAction` | Other client actions; `jsAction` carries JavaScript for the web SDK |

**`recommendProducts` params:**
- **Action ids:** `actionName`, `actionId`, `instanceId`.
- **Panel inputs, as JSON strings:** `staticItems`, `dynamicItems`, `inclusions`, `exclusions`, `productThreshold`. Other template keys such as `notificationTitle` are plain strings.
- `recommendedProducts`: a map from **algorithm key** to product list.
  - Static items are under `RECOMMENDATION_SOURCE_STATIC_ITEMS`.
  - Each dynamic item is under its own key, `source|timeFrame|score` (for example `RECOMMENDATION_SOURCE_ALL_PRODUCTS|TIME_FRAME_THIS_WEEK|SCORE_VIEW`).
  - A failed item gives an empty list; the other items are kept.
- `productCardDesign` (when the account has one), `type` (campaign type), `recommendationSettings`.

The action is left out entirely when fewer products than `productThreshold` came back. `productThreshold` is checked for `PC` (desktop) and `MOBILE`. `ios` and `android` events are never held back by it.

**Product items** in `recommendedProducts` are commons `Product` records serialised with `NON_DEFAULT`, so **`false`, `0` and null fields are left out**: a missing `inStock` means `false`. Fields:
- **Identity and links:** `productId`, `name`, `url` (with tracking parameters `_sgm_*`, or `utm_*` when the account enables UTM), `mUrl`, `iosDeepLink`, `androidDeepLink`.
- **Images:** `image`, `imageXS`/`S`/`M`/`L`/`XL`, `additionalImages`.
- **Prices:** `price`, `priceText`, `oldPrice`, `oldPriceText`, `specialPrice`, `specialPriceText`.
- **Catalogue:** `mainCategory`, `category` (**a list**), `brand`, `gender`, `labels`, `sizes`, `allSizes`, `colors`, `badges`, `params`, `paramsList`, `combineIds`, `groupId`, `language`, `currency`.
- **Stock:** `inStock`, `stockCount`, `stockRatio`, `stockStatus`.
- **Times (epoch milliseconds):** `lastUpdateTime`, `publishTime`, `lastBoughtTime`, `savingOverTime`.
- **Other:** `fb`, `scoreCount`, `reviewCount`.

### 2.4 `campaigns[i][j]`: engagements

Each item is a commons `Engagement` subclass, chosen by `type`. All of them carry:
- **Identity:** `type`, `name`, `instanceId`, `status`, `devices`.
- **Schedule:** `startDate`, `endDate`, `timing`, `frequency`.
- **Rules:** `filters`, `targeting`, `controlGroup`, `prioritized`.
- **Other:** `accountId`, `note`.

| `type` | Content fields (expressions already evaluated by gandalf) |
|---|---|
| `POPUP_BANNER` | `title`, `image`, `url`, `overlay`, `verticalPosition`, `horizontalPosition`, `html`, `css`, `preJs`, `postJs`, `pureHtml` |
| `NOTIFICATION_BAR` | `title`, `image`, `bgColor`, `textColor`, `url`, `verticalPosition`, `html`, `css`, `preJs`, `postJs`, `sticky` |
| `NEWSLETTER` | `title`, `description`, `placeholder`, `buttonSubmitText`, `buttonTextColor`, `buttonBgColor`, `termsText`, `termsUrl`, `verticalPosition`, `horizontalPosition`, `html`, `css`, `preJs`, `postJs`, `fullName`, `fullNamePlaceHolder`, `overlay` |
| `FORM` | `title`, `description`, `buttonSubmitText`, `overlay`, `verticalPosition`, `horizontalPosition`, `html`, `css`, `preJs`, `postJs`, `unlocked` |
| `HERO_BANNER` | `title`, `url`, `image`, `targetSelector`, `targetPosition`, `html`, `css`, `preJs`, `postJs` |
| `POPUP_BUILDER` | `html`, `css`, `js` |
| `HERO_BANNER_COUNTDOWN`, `NOTIFICATION_BAR_COUNTDOWN`, `POP_UP_BANNER_COUNTDOWN` | countdown variants |
| `WHEEL_OF_FORTUNE`, `SCRATCH`, `PERSONA_QUIZ` | gamification; need the account's engagement-plus feature |
| `ADDED_TO_BASKET`, `PRODUCT_PURCHASE_COUNTER`, `PRODUCT_VIEW_COUNTER`, `STOCK_COUNT`, `LAST_BOUGHT_TIME`, `SAVING_OVER`, `SCORE_AND_REVIEW`, `FAVORITE_ACTIVITY`, `LAST_VISIT_TIME`, `PREVIOUSLY_ADDED_TO_BASKET`, `SEE_ALL` | social proof |
| `SEGMENTATION` | never returned: it only changes the user's segments |

The content is written for the web: `html`, `css` and JavaScript. Native rendering of these campaigns is designed in SFY-28800, with the React Native SDK as the baseline.

### 2.5 `search[i]`

| Event | `search[i][0]` |
|---|---|
| `PAGE_VIEW`, search enabled | Initialisation map (`isExecutable`, `isExecutableForAfter`, `userGroup`, `initialCampaign`, UI selectors for the web) |
| `SEARCH` instant, query shorter than the minimum (3) | Before-search map (`products`, `mostSearchedProducts`, `campaign`, `banners`, `lastSearches`, assets) |
| `SEARCH` instant, longer query | After-search map |
| `SEARCH` faceted | Faceted response, or `{executable: false}` |
| `SEARCH` suggest | nothing; results are in `suggests[i]` |
| Control-group user | empty |

The detailed search shapes are documented in gandalf's `docs/technical/search.md` and the search service's documentation; the SDKs' existing search models already follow them.

## 3. Fixtures

| File | Shows |
|---|---|
| `add-events-success.json` | A page view answered with one `recommendProducts` action (static and dynamic items), one `POPUP_BANNER` engagement, an empty search entry, `u` and `experiments` |
| `add-events-rejected.json` | A batch rejected with `NO_USERID` |

Both are written from the source above, not recorded. Replacing them with recorded QA responses is listed in the gaps below.

### Open points

- **Recorded fixtures.** Replace the two fixtures with responses recorded from QA for a test account: one page view with a recommendation and an engagement, and one rejected call. The fixtures here are written from the code.
- **Engagement dates.** The serialised format of `startDate` and `endDate` is not confirmed. The fixtures leave them out, and the models should not depend on them.
- **Coupons.** The item shape of `coupons[i]` was not traced.

## 4. Gaps in this SDK (iOS)

Checked against `Sources/segmentify` on `master` (30 November 2026).

### 4.1 Requests the backend rejects

None known. An unknown enum value or a wrong type fails the parse of the whole body, so gandalf answers `NO_EVENT` and **every event in that call is lost**; `CheckoutStepContractTests` holds the checkout steps to the backend's set.

### 4.2 Fields the backend never sees

| Field | Why |
|---|---|
| `age`, `advertisingIdentifier`, `appVersion`, `carrier`, `deviceName`, `deviceType`, `extra`, `firstTime`, `local`, `token`, `apiKey` (in the body), `noUpdate` | Sent, but no commons event has them, so gandalf drops them |

### 4.3 Response sections this SDK ignores

| Key | Today |
|---|---|
| `campaigns` | Not read. Engagements for `PAGE_VIEW`, `CUSTOM_EVENT` and `INTERACTION` events are lost (SFY-28800) |
| `suggests`, `coupons`, `experiments`, `u` | Not read |
| `responses[i][j]` other than `recommendProducts` | Skipped (since SFY-28777) |
| product `iosDeepLink`, `androidDeepLink`, `fb` | Not in `ProductRecommendationModel` |
| product `inStock` missing | Read as `nil`; the backend means `false` (fields equal to `false` are left out) |

### 4.4 Already matching

- Event names, `userId`, `sessionId`, `device`/`os` (`ios`), `osversion`, `lang`, `currency`, `region`, `params`, `sdkVersion`, `testMode`.
- Every checkout step, including `customer-info` for `sendCustomerInformation` (it was `customer` before SFY-29151, which the backend rejected).
- Basket steps: `add`, `remove` and `clear` are sent lower-cased; an event with any other step is not sent (SFY-29151).
- `birthDate` on user register and update events, as `dd.MM.yyyy`; `yyyy-MM-dd` is converted and any other form is left out (SFY-29151).
- User steps, interaction and banner types.
- Search `type`, `trigger`, `ordering` and `filters`.
- `statusCode` other than `SUCCESS` is reported as a failure (SFY-28775).
