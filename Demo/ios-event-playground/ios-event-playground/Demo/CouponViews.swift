import DemoKit
import SwiftUI

/// The coupon campaigns (scratch card, wheel of fortune, countdown) the event
/// responses brought, newest first. Each can be played once. Shows the
/// campaign's instance id and type; the claim token never.
struct CouponsView: View {
    @ObservedObject private var coupons = Sdk.coupons

    var body: some View {
        List {
            if coupons.entries.isEmpty {
                Text("No coupon campaign has come with an event yet. One needs a pool-linked engagement campaign (scratch card, wheel of fortune or countdown) active on the playground account; then any event, such as opening the Home tab, can bring it.")
                    .foregroundColor(.secondary)
            } else {
                Section(footer: Text("Play claims the coupon. A campaign can be played once: its claim token works only once.")) {
                    ForEach(coupons.entries) { entry in
                        CouponRow(entry: entry, coupons: coupons)
                    }
                }
            }
        }
        .navigationTitle("Coupons")
    }
}

private struct CouponRow: View {
    let entry: CouponEntry
    let coupons: Coupons
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.offer.type ?? "Coupon campaign").font(.headline)
            Text(entry.offer.instanceId).font(.footnote).foregroundColor(.secondary)
            switch entry.state {
            case .idle:
                Button("Play") { coupons.play(entry.id) }
                    .buttonStyle(.borderedProminent)
            case .claiming:
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Claiming…").foregroundColor(.secondary)
                }
            case .won(let coupon):
                won(coupon)
            case .lost:
                Text("No luck this time")
            case .unavailable(let text):
                Text(text).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func won(_ coupon: WonCoupon) -> some View {
        Text("You won").foregroundColor(.green)
        Text(coupon.code).font(.system(.title3, design: .monospaced))
        if let text = coupon.text, !text.isEmpty {
            Text(text)
        }
        if let expiresAt = coupon.expiresAt {
            Text("Expires \(expiresAt, style: .date)").font(.footnote).foregroundColor(.secondary)
        }
        if let url = coupon.couponUrl {
            Link("Use the coupon", destination: url)
                .buttonStyle(.borderless)
        }
        Button(copied ? "Copied" : "Copy code") {
            copied = coupons.copyCode(entry.id)
        }
        .buttonStyle(.bordered)
    }
}
