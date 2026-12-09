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
        nil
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
        nil
    }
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
    public func add(_ product: Product) {}

    /// Takes the whole line out and returns it; nil when the product is not in the basket.
    @discardableResult
    public func remove(_ productId: String) -> BasketLine? { nil }

    public func clear() {}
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

    public init(events: ShopEvents, orderNumber: @escaping () -> String = { "VM-\(Int(Date().timeIntervalSince1970 * 1000))" }) {
        self.events = events
        self.orderNumber = orderNumber
    }

    /// The account's currency is USD.
    public static func formatPrice(_ amount: Double) -> String {
        String(format: "$%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
    }

    /// A page was opened; `onRows` gets its recommendation rows.
    public func openPage(_ category: String, subCategory: String? = nil, onRows: @escaping ([ProductRow]) -> Void) {}

    /// A row came into view. Reported once per answer of its page: a row in a
    /// scrolling list comes into view again whenever it is scrolled back to.
    public func rowShown(_ row: ProductRow) {}

    /// A product was opened; `from` is the row it was tapped in, if any.
    public func openProduct(_ product: Product, from: ProductRow?, onRows: @escaping ([ProductRow]) -> Void) {}

    public func addToBasket(_ product: Product) {}

    public func removeFromBasket(_ productId: String) {}

    /// The basket tab was opened.
    public func openBasket(onRows: @escaping ([ProductRow]) -> Void) {}

    /// Checkout, first step.
    public func submitCustomerDetails() {}

    /// Checkout, second step.
    public func submitPayment() {}

    /// Places the order and empties the basket; returns the order number, or nil for an empty basket.
    public func placeOrder(onRows: @escaping ([ProductRow]) -> Void) -> String? { nil }
}
