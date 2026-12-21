import Combine
import Foundation

/// A product as the shop's screens show it. It comes from a recommendation:
/// the SDK has no call that lists a catalog.
public struct Product: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let price: Double
    public let image: String?
    public let categories: [String]
    public let url: String?

    public init(id: String, name: String, price: Double, image: String?, categories: [String], url: String?) {
        self.id = id
        self.name = name
        self.price = price
        self.image = image
        self.categories = categories
        self.url = url
    }

    public var priceText: String { Shop.formatPrice(price) }

    /// Nil without a product id: nothing could be done with it. A product
    /// without a name is shown by its id.
    public static func recommended(id: String?, name: String?, price: Double?, images: [String?], categories: [String], url: String?) -> Product? {
        guard let id = filled(id) else {
            return nil
        }
        return Product(
            id: id,
            name: filled(name) ?? id,
            price: price ?? 0,
            image: images.compactMap(filled).first,
            categories: categories,
            url: filled(url)
        )
    }
}

/// One recommendation campaign's answer: a titled row of products.
public struct ProductRow: Hashable {
    public let title: String
    /// The campaign; without it the row's views and clicks cannot be reported.
    public let instanceId: String?
    /// The campaign's action, which a widget view names.
    public let actionId: String?
    public let products: [Product]

    public init(title: String, instanceId: String?, actionId: String?, products: [Product]) {
        self.title = title
        self.instanceId = instanceId
        self.actionId = actionId
        self.products = products
    }

    /// The row of one recommendation; nil when it has no products. A blank
    /// title becomes "Recommended", a blank campaign id none.
    public static func recommended(title: String?, instanceId: String?, actionId: String?, products: [Product]) -> ProductRow? {
        guard !products.isEmpty else {
            return nil
        }
        return ProductRow(title: filled(title) ?? "Recommended", instanceId: filled(instanceId), actionId: filled(actionId), products: products)
    }
}

/// The text, or nil when it is missing or blank.
private func filled(_ text: String?) -> String? {
    guard let text = text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return nil
    }
    return text
}

public struct BasketLine: Identifiable, Hashable {
    public let product: Product
    public internal(set) var quantity: Int

    public var id: String { product.id }
    public var total: Double { product.price * Double(quantity) }
}

/// The basket: in memory only, emptied by an order or by starting over.
/// Used from the main thread only.
public final class Basket: ObservableObject {
    @Published public private(set) var lines: [BasketLine] = []

    public init() {}

    public var total: Double { lines.reduce(0) { $0 + $1.total } }

    /// How many items, counting quantities.
    public var count: Int { lines.reduce(0) { $0 + $1.quantity } }

    /// One more of `product`; a product that is already in the basket keeps its line.
    public func add(_ product: Product) {
        if let index = lines.firstIndex(where: { $0.product.id == product.id }) {
            lines[index].quantity += 1
        } else {
            lines.append(BasketLine(product: product, quantity: 1))
        }
    }

    /// Takes the whole line out and returns it; nil when the product is not in the basket.
    @discardableResult
    public func remove(_ productId: String) -> BasketLine? {
        guard let index = lines.firstIndex(where: { $0.product.id == productId }) else {
            return nil
        }
        return lines.remove(at: index)
    }

    public func clear() {
        lines.removeAll()
    }
}

/// What the shop tells Segmentify, by the events' shared names. The app's
/// implementation calls the SDK; tests use one that writes the calls down.
///
/// There is no impression here: the SDK reports one itself for every
/// recommendation it hands over.
public protocol ShopEvents: AnyObject {
    func pageView(category: String, subCategory: String?, onRows: @escaping ([ProductRow]) -> Void)
    func productView(_ product: Product, onRows: @escaping ([ProductRow]) -> Void)
    func widgetView(_ row: ProductRow)
    func click(_ row: ProductRow, product: Product)
    func basketAdd(_ product: Product, quantity: Int)
    func basketRemove(_ product: Product, quantity: Int)
    func viewBasket(_ lines: [BasketLine], total: Double)
    func customerInformation(_ lines: [BasketLine], total: Double)
    func paymentInformation(_ lines: [BasketLine], total: Double)
    func purchase(_ lines: [BasketLine], total: Double, orderNo: String, onRows: @escaping ([ProductRow]) -> Void)
}

/// The shop flow: what a visitor does, and which events each step sends. The
/// order of the events is the one in the shared screen list (SFY-28798), so a
/// tester can follow a flow in the developer drawer. Used from the main thread only.
public final class Shop {
    public let basket = Basket()

    private let events: ShopEvents
    private let orderNumber: () -> String
    /// Rows already reported as seen since their page last answered.
    private var seen = Set<ProductRow>()
    /// Every product a recommendation row has brought: the only products the app can show.
    private var loaded: [String: Product] = [:]

    /// The product with `id`, if a row has brought it. The SDK has no call that looks a product up.
    public func loadedProduct(_ id: String) -> Product? {
        loaded[id]
    }

    public init(events: ShopEvents, orderNumber: @escaping () -> String = { "VM-\(Int(Date().timeIntervalSince1970 * 1000))" }) {
        self.events = events
        self.orderNumber = orderNumber
    }

    /// The account's currency is USD.
    public static func formatPrice(_ amount: Double) -> String {
        String(format: "$%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
    }

    /// A page was opened; `onRows` gets its recommendation rows.
    public func openPage(_ category: String, subCategory: String? = nil, onRows: @escaping ([ProductRow]) -> Void) {
        events.pageView(category: category, subCategory: subCategory, onRows: fresh(onRows))
    }

    /// `onRows`, for rows that count as not seen yet: a page that answers again shows its rows anew.
    private func fresh(_ onRows: @escaping ([ProductRow]) -> Void) -> ([ProductRow]) -> Void {
        { [weak self] rows in
            self?.seen.subtract(rows)
            rows.forEach { row in row.products.forEach { self?.loaded[$0.id] = $0 } }
            onRows(rows)
        }
    }

    /// A row came into view. Reported once per answer of its page: a row in a
    /// scrolling list comes into view again whenever it is scrolled back to.
    public func rowShown(_ row: ProductRow) {
        if row.instanceId != nil, seen.insert(row).inserted {
            events.widgetView(row)
        }
    }

    /// A product was opened; `from` is the row it was tapped in, if any.
    public func openProduct(_ product: Product, from: ProductRow?, onRows: @escaping ([ProductRow]) -> Void) {
        if let row = from, row.instanceId != nil {
            events.click(row, product: product)
        }
        events.productView(product, onRows: fresh(onRows))
    }

    public func addToBasket(_ product: Product) {
        basket.add(product)
        events.basketAdd(product, quantity: 1)
    }

    public func removeFromBasket(_ productId: String) {
        if let line = basket.remove(productId) {
            events.basketRemove(line.product, quantity: line.quantity)
        }
    }

    /// The basket tab was opened.
    public func openBasket(onRows: @escaping ([ProductRow]) -> Void) {
        openPage("Basket Page", onRows: onRows)
        if !basket.lines.isEmpty {
            events.viewBasket(basket.lines, total: basket.total)
        }
    }

    /// Checkout, first step.
    public func submitCustomerDetails() {
        if !basket.lines.isEmpty {
            events.customerInformation(basket.lines, total: basket.total)
        }
    }

    /// Checkout, second step.
    public func submitPayment() {
        if !basket.lines.isEmpty {
            events.paymentInformation(basket.lines, total: basket.total)
        }
    }

    /// Places the order and empties the basket; returns the order number, or nil for an empty basket.
    public func placeOrder(onRows: @escaping ([ProductRow]) -> Void) -> String? {
        guard !basket.lines.isEmpty else {
            return nil
        }
        let orderNo = orderNumber()
        events.purchase(basket.lines, total: basket.total, orderNo: orderNo, onRows: fresh(onRows))
        basket.clear()
        return orderNo
    }
}
