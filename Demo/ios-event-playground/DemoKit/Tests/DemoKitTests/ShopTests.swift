import XCTest
@testable import DemoKit

/// Writes down what the shop would send, in the words of the shared screen
/// list, and answers every page with `rowsFor` that page.
final class FakeShopEvents: ShopEvents {
    var sent: [String] = []
    private let rowsFor: (String) -> [ProductRow]

    init(rowsFor: @escaping (String) -> [ProductRow] = { _ in [] }) {
        self.rowsFor = rowsFor
    }

    private func basket(_ lines: [BasketLine], _ total: Double) -> String {
        lines.map { "\($0.product.id)x\($0.quantity)" }.joined(separator: ",") + " " + Shop.formatPrice(total)
    }

    func pageView(category: String, subCategory: String?, onRows: @escaping ([ProductRow]) -> Void) {
        let page = [category, subCategory].compactMap { $0 }.joined(separator: " ")
        sent.append("PAGE_VIEW \(page)")
        onRows(rowsFor(page))
    }

    func productView(_ product: Product, onRows: @escaping ([ProductRow]) -> Void) {
        sent.append("PRODUCT_VIEW \(product.id)")
        onRows(rowsFor("Product Page"))
    }

    func widgetView(_ row: ProductRow) { sent.append("INTERACTION widget-view \(row.instanceId ?? "nil")") }
    func click(_ row: ProductRow, product: Product) { sent.append("INTERACTION click \(row.instanceId ?? "nil") \(product.id)") }
    func basketAdd(_ product: Product, quantity: Int) { sent.append("BASKET_OPERATIONS add \(product.id)x\(quantity)") }
    func basketRemove(_ product: Product, quantity: Int) { sent.append("BASKET_OPERATIONS remove \(product.id)x\(quantity)") }
    func viewBasket(_ lines: [BasketLine], total: Double) { sent.append("CHECKOUT view-basket \(basket(lines, total))") }
    func customerInformation(_ lines: [BasketLine], total: Double) { sent.append("CHECKOUT customer-info \(basket(lines, total))") }
    func paymentInformation(_ lines: [BasketLine], total: Double) { sent.append("CHECKOUT payment-info \(basket(lines, total))") }

    func purchase(_ lines: [BasketLine], total: Double, orderNo: String, onRows: @escaping ([ProductRow]) -> Void) {
        sent.append("CHECKOUT purchase \(basket(lines, total)) \(orderNo)")
        onRows(rowsFor("Purchase Success Page"))
    }
}

private let shirt = Product(id: "shirt-1", name: "Linen Shirt", price: 49, image: "https://img.test/shirt.webp", categories: ["Clothing"], url: "https://shop.test/shirt")
private let mug = Product(id: "mug-1", name: "Stoneware Mug", price: 24, image: "https://img.test/mug.webp", categories: ["Home"], url: "https://shop.test/mug")
private let popular = ProductRow(title: "Popular right now", instanceId: "inst-home", actionId: "act-home", products: [shirt, mug])
private let similar = ProductRow(title: "Similar products", instanceId: "inst-product", actionId: "act-product", products: [mug])

/// The shop flow of the shared screen list: which events each step sends, in which order.
final class ShopTests: XCTestCase {
    private let events = FakeShopEvents { page in
        switch page {
        case "Home Page": return [popular]
        case "Product Page": return [similar]
        default: return []
        }
    }
    private lazy var shop = Shop(events: events, orderNumber: { "VM-1001" })

    func testTheWholeFlowSendsTheEventsOfTheScreenListInOrder() {
        var home: [ProductRow] = []
        shop.openPage("Home Page") { home = $0 }                      // 1 open the app
        guard let row = home.first else { return XCTFail("the home page has no row") }
        shop.rowShown(row)                                            // 2 a row scrolls into view
        shop.openProduct(shirt, from: row) { _ in }                   // 3 tap a product in a row
        shop.addToBasket(shirt)                                       // 4 add to basket
        shop.addToBasket(mug)
        shop.openBasket { _ in }                                      // 5 open the basket
        shop.removeFromBasket(mug.id)                                 // 6 remove a line
        shop.submitCustomerDetails()                                  // 7 checkout, customer details
        shop.submitPayment()                                          // 8 checkout, payment
        let orderNo = shop.placeOrder { _ in }                        // 9 place the order

        XCTAssertEqual(orderNo, "VM-1001")
        XCTAssertEqual(events.sent, [
            "PAGE_VIEW Home Page",
            "INTERACTION widget-view inst-home",
            "INTERACTION click inst-home shirt-1",
            "PRODUCT_VIEW shirt-1",
            "BASKET_OPERATIONS add shirt-1x1",
            "BASKET_OPERATIONS add mug-1x1",
            "PAGE_VIEW Basket Page",
            "CHECKOUT view-basket shirt-1x1,mug-1x1 $73.00",
            "BASKET_OPERATIONS remove mug-1x1",
            "CHECKOUT customer-info shirt-1x1 $49.00",
            "CHECKOUT payment-info shirt-1x1 $49.00",
            "CHECKOUT purchase shirt-1x1 $49.00 VM-1001",
        ])
    }

    func testACategoryPageSendsItsCategory() {
        shop.openPage("Category Page", subCategory: "Clothing") { _ in }

        XCTAssertEqual(events.sent, ["PAGE_VIEW Category Page Clothing"])
    }

    func testAPageHandsOverItsRows() {
        var rows: [ProductRow]?
        shop.openPage("Home Page") { rows = $0 }

        XCTAssertEqual(rows, [popular])
    }

    func testAProductOpenedFromOutsideARowSendsNoClick() {
        shop.openProduct(shirt, from: nil) { _ in }

        XCTAssertEqual(events.sent, ["PRODUCT_VIEW shirt-1"])
    }

    func testARowWithoutItsCampaignIsNotReported() {
        let anonymous = ProductRow(title: "Recommended", instanceId: nil, actionId: nil, products: [shirt])

        shop.rowShown(anonymous)
        shop.openProduct(shirt, from: anonymous) { _ in }

        XCTAssertEqual(events.sent, ["PRODUCT_VIEW shirt-1"])
    }

    func testARowThatScrollsAwayAndBackIsReportedAsSeenOnce() {
        shop.openPage("Home Page") { _ in }

        shop.rowShown(popular)
        shop.rowShown(popular)

        XCTAssertEqual(events.sent.filter { $0 == "INTERACTION widget-view inst-home" }.count, 1)
    }

    func testARowIsReportedAsSeenAgainWhenItsPageIsOpenedAgain() {
        shop.openPage("Home Page") { _ in }
        shop.rowShown(popular)

        shop.openPage("Home Page") { _ in }
        shop.rowShown(popular)

        XCTAssertEqual(events.sent.filter { $0 == "INTERACTION widget-view inst-home" }.count, 2)
    }

    func testRemovingALineReportsItsWholeQuantity() {
        shop.addToBasket(shirt)
        shop.addToBasket(shirt)

        shop.removeFromBasket(shirt.id)

        XCTAssertEqual(events.sent.last, "BASKET_OPERATIONS remove shirt-1x2")
        XCTAssertTrue(shop.basket.lines.isEmpty)
    }

    func testRemovingWhatIsNotInTheBasketSendsNothing() {
        shop.addToBasket(shirt)

        shop.removeFromBasket("unknown")

        XCTAssertEqual(events.sent, ["BASKET_OPERATIONS add shirt-1x1"])
    }

    func testAnEmptyBasketIsOpenedWithoutACheckoutEvent() {
        shop.openBasket { _ in }

        XCTAssertEqual(events.sent, ["PAGE_VIEW Basket Page"])
    }

    func testAnEmptyBasketCannotBeCheckedOutOrOrdered() {
        shop.openPage("Home Page") { _ in }
        shop.submitCustomerDetails()
        shop.submitPayment()

        XCTAssertNil(shop.placeOrder { _ in })
        XCTAssertEqual(events.sent, ["PAGE_VIEW Home Page"])
    }

    func testAnOrderEmptiesTheBasket() {
        shop.addToBasket(shirt)

        XCTAssertNotNil(shop.placeOrder { _ in })

        XCTAssertTrue(shop.basket.lines.isEmpty)
        XCTAssertEqual(shop.basket.count, 0)
    }

    // The basket

    func testAddingAProductTwiceMakesOneLineOfTwo() {
        let basket = Basket()
        basket.add(shirt)
        basket.add(shirt)
        basket.add(mug)

        XCTAssertEqual(basket.lines.map { "\($0.product.id)x\($0.quantity)" }, ["shirt-1x2", "mug-1x1"])
        XCTAssertEqual(basket.count, 3)
        XCTAssertEqual(basket.total, 122, accuracy: 0.001)
    }

    func testRemovingTakesTheWholeLineAndReturnsIt() {
        let basket = Basket()
        basket.add(shirt)
        basket.add(shirt)

        XCTAssertEqual(basket.remove(shirt.id)?.quantity, 2)
        XCTAssertTrue(basket.lines.isEmpty)
        XCTAssertNil(basket.remove(shirt.id))
    }

    // Products and rows from recommendations

    func testARecommendedProductBecomesAShopProduct() {
        let product = Product.recommended(id: "shirt-1", name: "Linen Shirt", price: 49, images: [nil, "", "https://img.test/m.webp"], categories: ["Clothing"], url: "https://shop.test/shirt")

        XCTAssertEqual(product?.id, "shirt-1")
        XCTAssertEqual(product?.name, "Linen Shirt")
        XCTAssertEqual(product?.priceText, "$49.00")
        XCTAssertEqual(product?.image, "https://img.test/m.webp")
    }

    func testARecommendedProductWithoutAnIdIsLeftOut() {
        XCTAssertNil(Product.recommended(id: nil, name: "Linen Shirt", price: 49, images: [], categories: [], url: nil))
        XCTAssertNil(Product.recommended(id: " ", name: "Linen Shirt", price: 49, images: [], categories: [], url: nil))
    }

    func testAProductWithoutANameIsShownByItsId() {
        XCTAssertEqual(Product.recommended(id: "shirt-1", name: nil, price: nil, images: [], categories: [], url: "")?.name, "shirt-1")
        XCTAssertNil(Product.recommended(id: "shirt-1", name: nil, price: nil, images: [], categories: [], url: "")?.url)
    }

    func testARecommendationWithProductsBecomesARow() {
        let row = ProductRow.recommended(title: "Popular right now", instanceId: "inst-1", actionId: "act-1", products: [shirt])

        XCTAssertEqual(row, ProductRow(title: "Popular right now", instanceId: "inst-1", actionId: "act-1", products: [shirt]))
    }

    func testARecommendationWithoutProductsIsNoRow() {
        XCTAssertNil(ProductRow.recommended(title: "Empty campaign", instanceId: "inst-2", actionId: nil, products: []))
    }

    func testABlankTitleAndABlankCampaignAreTreatedAsMissing() {
        let row = ProductRow.recommended(title: " ", instanceId: "", actionId: "", products: [mug])

        XCTAssertEqual(row?.title, "Recommended")
        XCTAssertNil(row?.instanceId)
        XCTAssertNil(row?.actionId)
    }

    func testPricesAreShownInTheAccountsCurrency() {
        XCTAssertEqual(Shop.formatPrice(1299.5), "$1299.50")
        XCTAssertEqual(Shop.formatPrice(24), "$24.00")
    }
}
