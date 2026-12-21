import DemoKit
import Foundation
import Segmentify

/// The only place the demo's screens call the SDK from. Every call is written
/// to `log`, so the developer drawer shows what a screen asked the SDK to do
/// and what came back. (The event playground keeps its own runner.)
enum Sdk {
    static let log = SdkLog()

    /// The SDK's HTTP requests, once `observeRequests` has been called.
    static let requests = RequestLog()

    /// The shop the screens use: its events go to the SDK.
    static let shop = Shop(events: SdkShopEvents())

    /// The search the screens use: its events go to the SDK.
    static let search = Search(events: SdkSearchEvents())

    /// The account the screens use: its events go to the SDK.
    static let account = Account(events: SdkAccountEvents())

    /// The coupon campaigns the event responses brought; claims go to the SDK.
    static let coupons = Coupons(claims: SdkCouponClaims())

    /// The push flow the screens and the app delegate use: its events go to the SDK.
    static let push = Push(events: SdkPushEvents.shared) { Sdk.shop.loadedProduct($0) != nil }

    /// The catalog's top categories. The SDK has no call that lists them.
    static let categories = ["Clothing", "Accessories", "Home"]

    /// Sends every HTTP request of the SDK to `requests`. The SDK reports on
    /// a background queue; the log belongs to the main thread.
    static func observeRequests() {
        SegmentifyManager.setRequestObserver { record in
            DispatchQueue.main.async {
                requests.add(
                    method: record.method,
                    url: record.url,
                    status: record.httpStatus,
                    error: record.error,
                    tookMillis: record.durationMillis,
                    requestBody: record.requestBody,
                    responseBody: record.responseBody
                )
            }
        }
    }

    /// Hands the coupon campaigns of every event response to `coupons`. The
    /// SDK calls the handler on the main queue. The call log gets the instance
    /// ids only, never a claim token.
    static func observeCouponCampaigns() {
        SegmentifyManager.sharedManager().couponCampaignHandler = { campaigns in
            let call = log.started("Coupon campaigns")
            log.answered(call, result: campaigns.map { "\($0.instanceId) (\($0.type ?? "no type"))" }.joined(separator: ", "))
            coupons.receive(campaigns.map { CouponOffer(instanceId: $0.instanceId, type: $0.type, claimToken: $0.claimToken) })
        }
    }

    /// Makes the SDK forget its user, signs the demo's user out without an event and empties the basket and both logs: the app continues as a new visitor.
    static func startOver() {
        SegmentifyManager.resetIdentity()
        shop.basket.clear()
        account.clear()
        coupons.clear()
        push.clear()
        log.clear()
        requests.clear()
    }
}

/// The shop's events as SDK calls. Answers are handed over on the main
/// thread, where the shop, the logs and the screens live.
///
/// The shop's product is written `DemoKit.Product` in this file: the SDK has
/// a public `Product` of its own (a faceted search result).
final class SdkShopEvents: ShopEvents {
    private var manager: SegmentifyManager { SegmentifyManager.sharedManager() }
    private var log: SdkLog { Sdk.log }

    // Events with an answer: the recommendations for the page the event belongs to.

    /// The two callbacks of a call written to the log as `name`; `onRows`
    /// gets the rows, or none when the call fails.
    private func answering(_ name: String, _ detail: String, _ onRows: @escaping ([ProductRow]) -> Void)
        -> (callback: ([RecommendationModel]) -> Void, onError: (SegmentifyError) -> Void) {
        let call = log.started(name, detail: detail)
        let log = self.log
        return (
            { recommendations in
                DispatchQueue.main.async {
                    let products = recommendations.reduce(0) { $0 + ($1.products?.count ?? 0) }
                    log.answered(call, result: "\(recommendations.count) recommendation(s), \(products) product(s)")
                    onRows(recommendations.compactMap(SdkShopEvents.row))
                }
            },
            { error in
                DispatchQueue.main.async {
                    log.failed(call, error: error.message)
                    onRows([])
                }
            }
        )
    }

    private static func row(of recommendation: RecommendationModel) -> ProductRow? {
        let products = (recommendation.products ?? []).compactMap { product in
            DemoKit.Product.recommended(
                id: product.productId,
                name: product.name,
                price: product.price?.doubleValue,
                images: [product.image, product.imageM, product.imageL, product.imageS],
                categories: product.categories ?? product.category ?? [],
                url: product.url
            )
        }
        // The SDK calls the campaign's action the recommendation's interaction id.
        return ProductRow.recommended(
            title: recommendation.notificationTitle,
            instanceId: recommendation.instanceId,
            actionId: recommendation.interactionId,
            products: products
        )
    }

    func pageView(category: String, subCategory: String?, onRows: @escaping ([ProductRow]) -> Void) {
        let page = PageModel()
        page.category = category
        page.subCategory = subCategory
        page.lang = SegmentifyConfiguration.language
        page.currency = SegmentifyConfiguration.currency
        let answer = answering("Page view", [category, subCategory].compactMap { $0 }.joined(separator: " · "), onRows)
        manager.sendPageView(segmentifyObject: page, callback: answer.callback, onError: answer.onError)
    }

    func productView(_ product: DemoKit.Product, onRows: @escaping ([ProductRow]) -> Void) {
        let model = ProductModel()
        model.productId = product.id
        model.name = product.name
        model.price = NSNumber(value: product.price)
        // A product view is refused without a URL and an image.
        model.url = product.url ?? ""
        model.image = product.image ?? ""
        model.inStock = true
        // Exactly one of category and categories must be filled.
        if product.categories.isEmpty {
            model.category = "Uncategorized"
        } else {
            model.categories = product.categories
        }
        model.lang = SegmentifyConfiguration.language
        model.currency = SegmentifyConfiguration.currency
        let answer = answering("Product view", product.name, onRows)
        manager.sendProductView(segmentifyObject: model, callback: answer.callback, onError: answer.onError)
    }

    func viewBasket(_ lines: [BasketLine], total: Double) {
        let answer = answering("View basket", summary(lines, total), { _ in })
        manager.sendViewBasket(segmentifyObject: checkout(lines, total), callback: answer.callback, onError: answer.onError)
    }

    func customerInformation(_ lines: [BasketLine], total: Double) {
        let answer = answering("Customer information", summary(lines, total), { _ in })
        manager.sendCustomerInformation(segmentifyObject: checkout(lines, total), callback: answer.callback, onError: answer.onError)
    }

    func paymentInformation(_ lines: [BasketLine], total: Double) {
        let answer = answering("Payment information", summary(lines, total), { _ in })
        manager.sendPaymentInformation(segmentifyObject: checkout(lines, total), callback: answer.callback, onError: answer.onError)
    }

    func purchase(_ lines: [BasketLine], total: Double, orderNo: String, onRows: @escaping ([ProductRow]) -> Void) {
        let order = checkout(lines, total)
        order.orderNo = orderNo
        let answer = answering("Purchase", "\(orderNo) · \(summary(lines, total))", onRows)
        manager.sendPurchase(segmentifyObject: order, callback: answer.callback, onError: answer.onError)
    }

    // Events without an answer: the SDK reports nothing back for them.

    /// A widget view names the campaign's action, as the impression the SDK
    /// sends by itself does.
    func widgetView(_ row: ProductRow) {
        guard let instanceId = row.instanceId else { return }
        let actionId = row.actionId ?? instanceId
        log.sent("Widget view", detail: "\(row.title) · \(actionId)")
        manager.sendWidgetView(instanceId: instanceId, interactionId: actionId)
    }

    /// A click names the product.
    func click(_ row: ProductRow, product: DemoKit.Product) {
        guard let instanceId = row.instanceId else { return }
        log.sent("Click", detail: "\(row.title) · \(product.id)")
        manager.sendClickView(instanceId: instanceId, interactionId: product.id)
    }

    func basketAdd(_ product: DemoKit.Product, quantity: Int) {
        basketStep("add", "Basket add", product, quantity)
    }

    func basketRemove(_ product: DemoKit.Product, quantity: Int) {
        basketStep("remove", "Basket remove", product, quantity)
    }

    private func basketStep(_ step: String, _ name: String, _ product: DemoKit.Product, _ quantity: Int) {
        let basket = BasketModel()
        basket.step = step
        basket.productId = product.id
        basket.quantity = NSNumber(value: quantity)
        basket.price = NSNumber(value: product.price)
        log.sent(name, detail: "\(product.name) × \(quantity)")
        manager.sendAddOrRemoveBasket(segmentifyObject: basket)
    }

    private func checkout(_ lines: [BasketLine], _ total: Double) -> CheckoutModel {
        let checkout = CheckoutModel()
        checkout.totalPrice = NSNumber(value: total)
        checkout.productList = lines.map { line -> [String: Any] in
            ["productId": line.product.id, "quantity": line.quantity, "price": line.product.price]
        }
        checkout.lang = SegmentifyConfiguration.language
        checkout.currency = SegmentifyConfiguration.currency
        return checkout
    }

    private func summary(_ lines: [BasketLine], _ total: Double) -> String {
        "\(lines.reduce(0) { $0 + $1.quantity }) item(s), \(Shop.formatPrice(total))"
    }
}

/// Search's events as SDK calls. Answers are handed over on the main thread.
/// The SDK sends the impression and the widget view of a search answer itself.
final class SdkSearchEvents: SearchEvents {
    private var manager: SegmentifyManager { SegmentifyManager.sharedManager() }
    private var log: SdkLog { Sdk.log }

    func search(_ query: String, onResults: @escaping (InstantResults) -> Void) {
        let page = SearchPageModel()
        page.query = query
        page.lang = SegmentifyConfiguration.language
        page.currency = SegmentifyConfiguration.currency
        let log = self.log
        let call = log.started("Search", detail: query.isEmpty ? "(empty query)" : query)
        manager.sendSearchPageView(
            segmentifyObject: page,
            callback: { answer in
                DispatchQueue.main.async {
                    let results = InstantResults(
                        query: query,
                        products: (answer.products ?? []).compactMap { result in
                            DemoKit.Product.recommended(
                                id: result.productId,
                                name: result.name,
                                price: result.price?.doubleValue,
                                images: [result.image, result.imageM, result.imageL, result.imageS],
                                categories: result.categories ?? result.category ?? [],
                                url: result.url
                            )
                        },
                        lastSearches: answer.lastSearches,
                        // The campaign (readable by an app since ios-sdk #68) says whether these
                        // are results of a query or what is shown before one.
                        instanceId: InstantResults.clickInstance(campaignId: answer.campaign?.instanceId, query: query)
                    )
                    log.answered(call, result: "\(results.products.count) product(s), \(results.lastSearches.count) last search(es)")
                    onResults(results)
                }
            },
            onError: { error in
                DispatchQueue.main.async {
                    log.failed(call, error: error.message)
                    onResults(InstantResults(query: query, products: [], lastSearches: [], instanceId: nil))
                }
            }
        )
    }

    func facetedSearch(_ query: String, sort: Sort, filters: [(facet: String, values: [String])], trigger: String, onResults: @escaping (FacetedResults) -> Void) {
        let page = SearchFacetPageModel()
        page.query = query
        // Says what made the page ask: the backend leaves filter changes out of its search reports.
        page.trigger = trigger
        page.ordering = FacetedOrdering(page: 1, sort: sort.rawValue)
        page.filters = filters.map { FacetedFilter(facet: $0.facet, values: $0.values) }
        page.lang = SegmentifyConfiguration.language
        page.currency = SegmentifyConfiguration.currency
        let chosen = filters.reduce(0) { $0 + $1.values.count }
        let log = self.log
        let call = log.started("Faceted search", detail: "\(query) · \(sort.title) · \(chosen) filter(s) · \(trigger)")
        manager.sendFacetedSearchPageView(
            segmentifyObject: page,
            callback: { answer in
                DispatchQueue.main.async {
                    let facets = (answer.facets ?? []).compactMap { facet in
                        SearchFacet.described(
                            property: facet.property,
                            values: (facet.items ?? []).map { (value: $0.value, count: $0.count) },
                            chosen: (facet.filtered ?? []).compactMap { $0.value as? String }
                        )
                    }
                    let results = FacetedResults(
                        query: query,
                        // The SDK hands faceted results over as a type of its own.
                        products: (answer.products ?? []).compactMap { result in
                            DemoKit.Product.recommended(
                                id: result.productId,
                                name: result.name,
                                price: result.price,
                                images: [result.image],
                                categories: result.category ?? [],
                                url: result.url
                            )
                        },
                        facets: facets,
                        total: answer.meta?.total,
                        instanceId: answer.instanceId
                    )
                    log.answered(call, result: "\(results.total) result(s), \(results.facets.count) facet(s)")
                    onResults(results)
                }
            },
            onError: { error in
                DispatchQueue.main.async {
                    log.failed(call, error: error.message)
                    onResults(FacetedResults(query: query, products: [], facets: [], total: nil, instanceId: nil))
                }
            }
        )
    }

    /// A tapped search result names the kind of result (or the faceted campaign) and the product.
    func searchClick(instanceId: String, product: DemoKit.Product) {
        log.sent("Search click", detail: product.name)
        manager.sendSearchClickView(instanceId: instanceId, interactionId: product.id)
    }

    func clearLastSearch(_ keyword: String) {
        let user = UserModel()
        user.lastSearchDeletedKeywords = keyword
        log.sent("Clear last search", detail: keyword)
        manager.sendUserClearLastSearchHistory(segmentifyObject: user)
    }
}

/// The account flow as SDK calls. Customers use the user events or the CDP
/// events; the demo sends both. None of these calls has a callback: the
/// request log shows whether they arrived. The call log gets no e-mail or
/// phone: it is shown without the switch that guards request bodies.
final class SdkAccountEvents: AccountEvents {
    private var manager: SegmentifyManager { SegmentifyManager.sharedManager() }
    private var log: SdkLog { Sdk.log }

    private func user(_ profile: Profile) -> UserModel {
        let user = UserModel()
        user.email = profile.email
        user.fullName = profile.fullName.isEmpty ? nil : profile.fullName
        user.mobilePhone = profile.phone.isEmpty ? nil : profile.phone
        return user
    }

    private func cdp(_ profile: Profile) -> CdpEventsPayload {
        var payload: CdpEventsPayload = ["email": profile.email]
        if !profile.fullName.isEmpty { payload["fullName"] = profile.fullName }
        if !profile.phone.isEmpty { payload["phone"] = profile.phone }
        return payload
    }

    func register(_ profile: Profile) {
        log.sent("User register")
        manager.sendUserRegister(segmentifyObject: user(profile))
        log.sent("CDP register")
        manager.registerUser(cdp(profile))
    }

    func signIn(_ profile: Profile) {
        log.sent("User login")
        manager.sendUserLogin(segmentifyObject: user(profile))
        log.sent("CDP login")
        manager.loginUser(cdp(profile))
        log.sent("CDP identify")
        manager.identifyUser(cdp(profile))
    }

    func update(_ profile: Profile) {
        log.sent("User update")
        manager.sendUserUpdate(segmentifyObject: user(profile))
    }

    func signOut(_ profile: Profile) {
        log.sent("User logout")
        manager.sendUserLogout(segmentifyObject: user(profile))
        log.sent("CDP logout")
        manager.logoutUser(cdp(profile))
    }

    func subscribe(_ channel: ConsentChannel, profile: Profile) {
        log.sent("CDP subscribe", detail: channel.title)
        switch channel {
        // The demo's switches are about marketing messages. Only e-mail takes a purpose in this SDK.
        case .email: manager.subscribeUser(.email(email: profile.email, purpose: "MARKETING"))
        case .sms: manager.subscribeUser(.sms(phoneNumber: profile.phone))
        case .whatsapp: manager.subscribeUser(.whatsapp(phoneNumber: profile.phone))
        case .call: manager.subscribeUser(.call(phoneNumber: profile.phone))
        }
    }

    func unsubscribe(_ channel: ConsentChannel, profile: Profile) {
        log.sent("CDP unsubscribe", detail: channel.title)
        switch channel {
        case .email: manager.unsubscribeUser(CdpUnsubscribePayload(channel: .email, email: profile.email))
        case .sms: manager.unsubscribeUser(CdpUnsubscribePayload(channel: .sms, phoneNumber: profile.phone))
        case .whatsapp: manager.unsubscribeUser(CdpUnsubscribePayload(channel: .whatsapp, phoneNumber: profile.phone))
        case .call: manager.unsubscribeUser(CdpUnsubscribePayload(channel: .call, phoneNumber: profile.phone))
        }
    }

    func traits(_ profile: Profile, consents: [ConsentChannel: Bool]) {
        let set = ConsentChannel.allCases.compactMap { channel in consents[channel].map { "\(channel.title) \($0 ? "on" : "off")" } }
        log.sent("CDP user traits", detail: set.joined(separator: ", "))
        var payload = cdp(profile)
        // A channel that was never set is left out here; the SDK sends it as NOT_SET.
        let keys: [ConsentChannel: String] = [.email: "emailConsent", .sms: "smsConsent", .whatsapp: "whatsappConsent", .call: "callConsent"]
        for (channel, on) in consents {
            if let key = keys[channel] {
                payload[key] = (on ? CdpConsent.subscribed : CdpConsent.unsubscribed).rawValue
            }
        }
        manager.userTraits(payload)
    }
}

/// Coupon claims as SDK calls. The call log gets the campaign and the result
/// (WIN, LOSE, UNAVAILABLE) only: the claim token and the coupon code are as
/// good as the coupon.
final class SdkCouponClaims: CouponClaims {
    private var manager: SegmentifyManager { SegmentifyManager.sharedManager() }
    private var log: SdkLog { Sdk.log }

    func claim(_ offer: CouponOffer, completion: @escaping (CouponClaimAnswer) -> Void) {
        let log = self.log
        let call = log.started("Coupon claim", detail: offer.instanceId)
        // The SDK answers once, on the main queue.
        manager.claimCoupon(token: offer.claimToken, instanceId: offer.instanceId) { result in
            log.answered(call, result: result.result)
            completion(CouponClaimAnswer(
                result: result.result,
                code: result.code,
                couponUrl: result.couponUrl,
                text: result.description,
                expiresAt: result.expiresAt,
                fallbackText: result.fallbackText
            ))
        }
    }

    func copy(code: String) {
        log.sent("Copy coupon code")
        manager.copyCouponCode(code)
    }
}

/// The push flow as SDK calls. None of them has a callback: the request log
/// shows whether they arrived. The call log gets no token: it identifies the
/// device.
final class SdkPushEvents: PushEvents {
    static let shared = SdkPushEvents()

    private var manager: SegmentifyManager { SegmentifyManager.sharedManager() }
    private var log: SdkLog { Sdk.log }
    /// The payloads of the notices handed out, by the notice's id. A handful at most while the app runs.
    private var payloads: [String: SegmentifyPushPayload] = [:]

    /// What the push screen shows for a push, and the handle to report it with.
    func notice(for userInfo: [AnyHashable: Any]) -> PushNotice {
        let payload = SegmentifyPushPayload(userInfo: userInfo)
        let id = UUID().uuidString
        payloads[id] = payload
        let buttons = payload.actions.enumerated().compactMap { index, action -> PushButton? in
            let actionId = "action\(index)"
            return action.title.isEmpty ? nil : PushButton(actionId: actionId, title: action.title, link: payload.buttonTargetUrl(for: actionId))
        }
        return PushNotice(id: id, title: payload.title, message: payload.message, link: payload.targetUrl, campaign: payload.instanceId, buttons: buttons)
    }

    func register(token: String) {
        log.sent("Push subscription")
        let subscription = NotificationModel()
        subscription.type = NotificationType.PERMISSION_INFO
        subscription.providerType = ProviderType.FIREBASE
        subscription.deviceToken = token
        manager.sendNotification(segmentifyObject: subscription)
    }

    func received(_ notice: PushNotice) {
        log.sent("Notification view", detail: notice.campaign ?? "")
        if let payload = payloads[notice.id] {
            manager.handlePushReceived(payload)
        }
    }

    func clicked(_ notice: PushNotice, actionId: String?) {
        log.sent("Notification click", detail: [notice.campaign, actionId].compactMap { $0 }.joined(separator: " · "))
        guard let payload = payloads[notice.id] else { return }
        if let actionId = actionId {
            manager.handlePushClicked(payload, actionIdentifier: actionId)
        } else {
            manager.handlePushClicked(payload)
        }
    }
}
