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

    private var lead: String {
        switch reason {
        case .triesUsed(let id): "You’ve used your 3 free tries with \(CameraLook.look(id).name)."
        case .asked: "Add the other 7 cameras to your 3 free ones."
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
            Text("Take home the full set").font(.host(46, .heavy)).tracking(-1.6)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            group
            VStack(alignment: .leading, spacing: 4) {
                Text(lead).font(.host(19, .bold))
                Text(reason == .asked ? "Every look, for photos and video." : "Get all 7 paid cameras, for photos and video.").font(.host(16, .medium))
            }
            .fixedSize(horizontal: false, vertical: true)
            prices
            Button(reason == .asked ? "Not now" : "Keep my 3 free cameras", action: close)
                .font(.host(17, .bold)).frame(maxWidth: .infinity, minHeight: 44).disabled(isBusy)
            VStack(spacing: 0) {
                Text("One payment. It’s not a subscription, so nothing renews.").font(.host(13, .medium)).multilineTextAlignment(.center)
                HStack(spacing: 24) {
                    Button("Restore", action: restore)
                    Link("Terms", destination: AppInfo.termsURL)
                    Button("Privacy") { showsPrivacy = true }
                }
                .font(.host(13)).frame(minHeight: 40)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 24).padding(.top, 20)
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
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(product.displayPrice).font(.host(22, .heavy)).tracking(-0.4)
                Text("once").font(.host(17))
            }
        }
        .buttonStyle(WideButton(back: .payInk, front: .white))
        .accessibilityLabel("Buy, \(product.displayPrice) once")
        .accessibilityIdentifier("buy")
    }

    private var thanks: some View {
        VStack(alignment: .leading, spacing: 14) {
            group
            Text("All ten are yours").font(.host(46, .heavy)).tracking(-1.6).accessibilityAddTraits(.isHeader)
            Text("Thank you. You paid once, so there is nothing to renew.")
                .font(.host(17, .medium))
            Button(backWords, action: done).buttonStyle(WideButton(back: .payInk, front: .white)).padding(.top, 8)
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
    }

    private var backWords: String {
        if case .triesUsed(let id) = reason { return "Back to \(CameraLook.look(id).name)" }
        return "Done"
    }

    private func buy(_ product: Product) {
        isBusy = true
        Task {
            switch await shop.buy(product) {
            case .bought: withAnimation { isBought = true }
            case .waiting: message = "Waiting for approval. The cameras unlock by themselves as soon as it’s approved."
            case .failed(let words): message = words
            case .cancelled: break
            }
            isBusy = false
        }
    }

    private func restore() {
        isBusy = true
        Task {
            if await shop.restore() { withAnimation { isBought = true } } else { message = "No purchase was found for this Apple Account." }
            isBusy = false
        }
    }
}
