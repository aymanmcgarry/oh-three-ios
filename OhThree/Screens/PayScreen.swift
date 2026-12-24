import StoreKit
import SwiftUI

/// The only screen that asks for money. It turns into the thank-you when something is bought.
struct PayScreen: View {
    let reason: AppModel.PayReason
    let close: () -> Void
    let done: () -> Void

    @Environment(AppModel.self) private var model
    @State private var isBusy = false
    @State private var isBought = false
    @State private var message: String?
    @State private var showsPrivacy = false

    private var shop: Purchases { model.purchases }
    private var calendar: CameraCalendar { model.calendar }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xE23C0B), .payOrange, Color(hex: 0xF5521F)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if isBought { thanks } else { offer }
        }
        .foregroundStyle(Color.payInk)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .preferredColorScheme(.light)
        // Also when a parent approves it later, or a held-up payment goes through.
        .onChange(of: shop.isPaid) { if $1 { message = nil; withAnimation { isBought = true } } }
        .sheet(isPresented: $showsPrivacy) { PrivacyScreen() }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK", role: .cancel) {} }
    }

    private var lead: LocalizedStringKey {
        switch reason {
        case .triesUsed(let id): "You’ve used your 3 free tries with \(CameraLook.look(id).name)."
        case .asked: "Add \(calendar.shelf.filter { !$0.isFree }.count) cameras to your 3 free ones."
        }
    }

    private var group: some View {
        Color.clear.overlay { Image("group").resizable().scaledToFill() }
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .padding(.horizontal, -24)
            .accessibilityHidden(true)
    }

    private var offer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shoot with\nthe full set").font(.host(42, .heavy)).tracking(-1.5)
                .fixedSize(horizontal: false, vertical: true).accessibilityLabel("Shoot with the full set").accessibilityAddTraits(.isHeader)
            group
            VStack(alignment: .leading, spacing: 6) {
                Text(lead).font(.host(18, .bold))
                Text("All \(calendar.shelf.count) cameras, for photos and video.").font(.host(16, .medium))
            }
            .fixedSize(horizontal: false, vertical: true)
            if let look = calendar.newThisMonth ?? calendar.coming.first { nextCamera(look) }
            prices
            Text("Renews every month until you cancel. Cancel any time in iPhone Settings.")
                .font(.host(14, .medium)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                Button(reason == .asked ? "Not now" : "Keep my 3 free cameras", action: close)
                    .font(.host(17, .bold)).frame(maxWidth: .infinity, minHeight: 44).disabled(isBusy)
                HStack(spacing: 24) {
                    Button("Restore", action: restore)
                    Link("Terms", destination: AppInfo.termsURL)
                    Button("Privacy") { showsPrivacy = true }
                }
                .font(.host(14)).frame(minHeight: 40)
            }
        }
        .padding(.horizontal, 24).padding(.top, 20)
    }

    /// What the plan adds each month, shown with the real camera and its real date.
    private func nextCamera(_ look: CameraLook) -> some View {
        HStack(spacing: 14) {
            look.art.resizable().scaledToFit().frame(width: 62 * look.artScale, height: 62 * look.artScale)
                .frame(width: 66, height: 54).background(look.back, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 1) {
                Text("1 new camera every month").font(.host(16, .bold))
                Text(calendar.newThisMonth == look ? "New now: \(look.name)" : "Next: \(look.name), \(CameraCalendar.month(of: look)?.nameOfFirstDay ?? "")").font(.host(15, .medium))
            }
            Spacer(minLength: 0)
        }
        .padding(8).background(.white.opacity(0.24), in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var prices: some View {
        switch shop.shelf {
        case .ready:
            if let product = shop.product { price(product).disabled(isBusy) }
        case .loading: ProgressView().tint(.payInk).frame(maxWidth: .infinity, minHeight: 64)
        case .failed:
            Button("The price didn’t load. Try again") { Task { await shop.load() } }.buttonStyle(WideButton(back: .payInk, front: .white))
        }
    }

    private func price(_ product: Product) -> some View {
        Button { buy(product) } label: {
            // One sentence, so a translation can put the price where its language wants it.
            Text("\(Text(product.displayPrice).font(.host(28, .heavy)).tracking(-0.6)) a month").font(.host(18))
        }
        .buttonStyle(WideButton(back: .payInk, front: .white))
        .accessibilityLabel("Start the monthly plan, \(product.displayPrice) a month")
        .accessibilityIdentifier("buy")
    }

    private var thanks: some View {
        VStack(alignment: .leading, spacing: 14) {
            group
            Text("The full set\nis open").font(.host(46, .heavy)).tracking(-1.6).accessibilityLabel("The full set is open").accessibilityAddTraits(.isHeader)
            Text("Thank you. Your plan renews every month until you cancel, in this app’s Settings or in iPhone Settings.")
                .font(.host(17, .medium))
            Button(backWords, action: done).buttonStyle(WideButton(back: .payInk, front: .white)).padding(.top, 8)
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
    }

    private var backWords: LocalizedStringKey {
        if case .triesUsed(let id) = reason { "Back to \(CameraLook.look(id).name)" } else { "Done" }
    }

    private func buy(_ product: Product) {
        isBusy = true
        Task {
            switch await shop.buy(product) {
            case .bought: withAnimation { isBought = true }
            case .waiting: message = String(localized: "Waiting for approval. The cameras unlock by themselves as soon as it’s approved.")
            case .failed(let words): message = words
            case .cancelled: break
            }
            isBusy = false
        }
    }

    private func restore() {
        isBusy = true
        Task {
            if await shop.restore() { withAnimation { isBought = true } } else { message = String(localized: "No running plan was found for this Apple Account.") }
            isBusy = false
        }
    }
}
