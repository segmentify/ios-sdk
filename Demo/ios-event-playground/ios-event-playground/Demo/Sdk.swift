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

    /// Makes the SDK forget its user and empties the basket and both logs: the app continues as a new visitor.
    static func startOver() {
        SegmentifyManager.resetIdentity()
        shop.basket.clear()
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
        let answer = answering("DemoKit.Product view", product.name, onRows)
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
