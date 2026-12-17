import DemoKit
import SwiftUI

/// The rows of a page: a note while its event is on its way or when nothing
/// came back, else one row per campaign.
struct RowsView: View {
    let rows: [ProductRow]?
    var waiting: String?
    var empty: String?

    var body: some View {
        if let rows = rows {
            if rows.isEmpty, let empty = empty {
                Text(empty).foregroundColor(.secondary)
            }
            ForEach(rows, id: \.self) { row in
                ProductRowView(row: row)
            }
        } else if let waiting = waiting {
            Text(waiting).foregroundColor(.secondary)
        }
    }
}

/// One campaign's products, side by side. Reported as seen when it appears.
struct ProductRowView: View {
    let row: ProductRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.title).font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(row.products) { product in
                        NavigationLink(destination: ProductView(product: product, from: row)) {
                            VStack(alignment: .leading, spacing: 4) {
                                ProductImage(product: product).frame(width: 140, height: 140).clipped()
                                Text(product.name).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                                Text(product.priceText).font(.footnote).foregroundColor(.secondary)
                            }
                            .frame(width: 140, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .onAppear { Sdk.shop.rowShown(row) }
    }
}

struct ProductImage: View {
    let product: Product

    var body: some View {
        AsyncImage(url: product.image.flatMap { URL(string: $0) }) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Color.secondary.opacity(0.15)
        }
        .accessibilityLabel(product.name)
    }
}

/// Screen 2: the products of one category, from the category page's recommendations.
struct CategoryView: View {
    let category: String
    @State private var rows: [ProductRow]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RowsView(
                    rows: rows,
                    waiting: "Asking for the recommendations of \(category)…",
                    empty: "Nothing to show for \(category). This screen lists what the category page's recommendation campaigns return, and none answered; the Developer drawer shows the call."
                )
            }
            .padding(16)
        }
        .navigationTitle(category)
        .onAppear { Sdk.shop.openPage("Category Page", subCategory: category) { rows = $0 } }
    }
}

/// Screen 3: one product, add to basket, and the product page's recommendations.
struct ProductView: View {
    let product: Product
    /// The row the product was tapped in, if any.
    let from: ProductRow?
    @State private var rows: [ProductRow]?
    /// The click belongs to the tap that opened the screen, not to coming back to it.
    @State private var opened = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ProductImage(product: product).aspectRatio(1, contentMode: .fit).clipped()
                Text(product.name).font(.title2.weight(.semibold))
                Text(product.priceText).font(.headline)
                Button("Add to basket") { Sdk.shop.addToBasket(product) }
                    .buttonStyle(.borderedProminent)
                RowsView(rows: rows)
            }
            .padding(16)
        }
        .navigationTitle(product.name)
        .onAppear {
            Sdk.shop.openProduct(product, from: opened ? nil : from) { rows = $0 }
            opened = true
        }
    }
}

/// Screen 4: the basket's lines and total, and the basket page's recommendations.
struct BasketView: View {
    @ObservedObject private var basket = Sdk.shop.basket
    @State private var rows: [ProductRow]?
    @State private var checkingOut = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Basket").font(.title2.weight(.semibold))
                if basket.lines.isEmpty {
                    Text("Your basket is empty.").foregroundColor(.secondary)
                } else {
                    ForEach(basket.lines) { line in
                        HStack(spacing: 12) {
                            ProductImage(product: line.product).frame(width: 56, height: 56).clipped()
                            VStack(alignment: .leading) {
                                Text(line.product.name)
                                Text("\(line.quantity) × \(line.product.priceText)").font(.footnote).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Remove") { Sdk.shop.removeFromBasket(line.product.id) }
                        }
                        Divider()
                    }
                    Text("Total: \(Shop.formatPrice(basket.total))").font(.headline)
                    Button("Checkout") { checkingOut = true }
                        .buttonStyle(.borderedProminent)
                }
                RowsView(rows: rows)
            }
            .padding(16)
        }
        // Outside the lines above: an order empties the basket, and a link that
        // left the screen with them would close the order's screen.
        .background(
            NavigationLink(destination: CheckoutView(), isActive: $checkingOut) { EmptyView() }.hidden()
        )
        .onAppear { Sdk.shop.openBasket { rows = $0 } }
    }
}

/// Screens 5 and 6. Checkout is two steps on one screen; nothing is asked for
/// and nothing is charged, because the checkout events carry the basket, not
/// the customer. Once the order is placed the same screen shows its number
/// and the purchase's recommendations.
struct CheckoutView: View {
    @ObservedObject private var basket = Sdk.shop.basket
    @Environment(\.dismiss) private var dismiss
    @State private var payment = false
    @State private var orderNo: String?
    @State private var orderRows: [ProductRow]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let orderNo = orderNo {
                    Text("Order placed").font(.title2.weight(.semibold))
                    Text("Order number \(orderNo)")
                    RowsView(rows: orderRows)
                    Button("Back to the shop") { dismiss() }.buttonStyle(.borderedProminent)
                } else {
                    Text(payment ? "Step 2 of 2: payment" : "Step 1 of 2: your details").font(.title2.weight(.semibold))
                    Text("This is a demo: no details are asked for and nothing is charged. Each step sends its checkout event.")
                        .foregroundColor(.secondary)
                    ForEach(basket.lines) { line in
                        Text("\(line.quantity) × \(line.product.name) · \(Shop.formatPrice(line.total))")
                    }
                    Text("Total: \(Shop.formatPrice(basket.total))").font(.headline)
                    if payment {
                        Button("Place order") {
                            Sdk.shop.submitPayment()
                            // The purchase's recommendations arrive after the order is shown.
                            orderNo = Sdk.shop.placeOrder { orderRows = $0 }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(basket.lines.isEmpty)
                    } else {
                        Button("Continue to payment") {
                            Sdk.shop.submitCustomerDetails()
                            payment = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(basket.lines.isEmpty)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(orderNo == nil ? "Checkout" : "Order placed")
    }
}
