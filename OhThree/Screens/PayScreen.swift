import StoreKit
import SwiftUI

/// The only screen that asks for money. It comes up by itself once ever, after the first picture. It turns into the thank-you when something is bought.
struct PayScreen: View {
    let reason: AppModel.PayReason
    let close: () -> Void
    let done: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var isBusy = false
    @State private var isBought = false
    @State private var message: String?
    @State private var showsPrivacy = false

    private var shop: Purchases { model.purchases }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xE23C0B), .payOrange, Color(hex: 0xF5521F)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if isBought { thanks.dynamicTypeSize(...DynamicTypeSize.xLarge) } else { offer }
        }
        .belowWindowButtons()
        .roomForArabic()
        .onAppear { trace("prices appear") }
        .foregroundStyle(Color.payInk)
        .preferredColorScheme(.light)
        // Also when a parent approves it later, or a held-up payment goes through.
        .onChange(of: shop.isPaid) { if $1 { message = nil; withAnimation { isBought = true } } }
        // Counts as seen only when there was a price to see.
        .onChange(of: shop.shelf, initial: true) { if $1 == .ready { model.prefs.hasSeenPrices = true } }
        // Without a connection at the start there was no price yet. By now there may be one.
        .task { if shop.shelf == .failed { await shop.load() } }
        .sheet(isPresented: $showsPrivacy) { PrivacyScreen() }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK", role: .cancel) {} }
    }

    private var lead: LocalizedStringKey {
        switch reason {
        case .triesUsed(let id): "You’ve used your 3 free tries with \(CameraLook.look(id).name)."
        case .asked: "Add \(CameraLook.all.filter { !$0.isFree }.count) cameras to your 3 free ones."
        case .firstPicture: "Your first shot is saved. Make the next one look completely different."
        }
    }

    private var group: some View {
        // A thin strip of cameras looks broken, so without enough room there is no picture.
        // Beside a clock the picture can't reach the right side, so it shows the whole group and all its sides fade out.
        let fades = ScreenEdges.hasSideClock
        let side: Color = fades ? .clear : .black
        let top: CGFloat = fades ? 0.08 : 0.18, bottom: CGFloat = fades ? 0.9 : 0.8
        return GeometryReader { space in
            let width = fades ? min(space.size.width, space.size.height * 1.7) : space.size.width
            let height = fades ? min(space.size.height, width / 1.6) : space.size.height
            Image("group").resizable().scaledToFill().frame(width: width, height: height)
                .mask {
                    LinearGradient(stops: [.init(color: side, location: 0), .init(color: .black, location: 0.12), .init(color: .black, location: 0.88), .init(color: side, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: top), .init(color: .black, location: bottom), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .frame(width: space.size.width, height: space.size.height).opacity(space.size.height < 84 ? 0 : 1)
        }
            .padding(.horizontal, -24)
            .accessibilityHidden(true)
    }

    /// With the largest text sizes the picture makes way, the words scroll, and the buttons stay in sight.
    private var offer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if textSize.isAccessibilitySize {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) { title(size: 30); words; newCamera(.newest) }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                title(size: 42)
                group
                words
                newCamera(.newest)
            }
            buttons
        }
        .dynamicTypeSize(...(textSize.isAccessibilitySize ? DynamicTypeSize.accessibility1 : .xLarge))
        .padding(.horizontal, 24).padding(.top, 20)
    }

    private func title(size: CGFloat) -> some View {
        Text("Shoot with\nthe full set").font(.host(size, .heavy)).tight(1.5)
            .fixedSize(horizontal: false, vertical: true).accessibilityLabel("Shoot with the full set").accessibilityAddTraits(.isHeader)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(lead).font(.host(18, .bold))
            Text("All \(CameraLook.all.count) cameras, for photos and video.").font(.host(16, .medium))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            prices
            Text("Renews every month until you cancel. Cancel any time in iPhone Settings.")
                .font(.host(14)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                Button(action: close) {
                    Text(closeWords).font(.host(17, .bold)).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                // Always works, so a slow App Store can't lock anyone in here. A purchase that comes through later still opens the cameras.
                .accessibilityIdentifier("closePrices")
                // On one line where it fits, below each other where it doesn't.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { smallButtons }
                    VStack(spacing: 0) { smallButtons }
                }
            }
        }
    }

    @ViewBuilder private var smallButtons: some View {
        Button(action: restore) { small("Restore") }.disabled(isBusy)
        Link(destination: AppInfo.termsURL) { small("Terms") }
        Button { showsPrivacy = true } label: { small("Privacy") }
    }

    private var closeWords: LocalizedStringKey {
        if case .triesUsed = reason { "Keep my 3 free cameras" } else { "Not now" }
    }

    private func small(_ words: LocalizedStringKey) -> some View {
        Text(words).font(.host(14)).fixedSize().padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
    }

    /// What the plan adds each month, shown with the one this version brought.
    private func newCamera(_ look: CameraLook) -> some View {
        HStack(spacing: 14) {
            look.art.resizable().scaledToFit().frame(width: 62 * look.artScale, height: 62 * look.artScale)
                .frame(width: 66, height: 54).background(look.back, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 1) {
                Text("1 new camera every month").font(.host(16, .bold))
                Text("Newest: \(look.name)").font(.host(15, .medium))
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
            Button("The price didn’t load. Try again") { Task { await shop.refresh() } }.buttonStyle(WideButton(back: .payInk, front: .white))
        }
    }

    private func price(_ product: Product) -> some View {
        Button { buy(product) } label: {
            // One sentence, so a translation can put the price where its language wants it.
            VStack(spacing: 0) {
                Text("Subscribe").font(.host(16, .bold))
                Text("\(Text(product.displayPrice).font(.host(28, .heavy)).tight(0.6)) a month").font(.host(18))
            }
            .padding(.vertical, 8)
        }
        .buttonStyle(WideButton(back: .payInk, front: .white))
        .accessibilityLabel("Subscribe, \(product.displayPrice) a month")
        .accessibilityIdentifier("buy")
    }

    private var thanks: some View {
        VStack(alignment: .leading, spacing: 14) {
            group
            Text("The full set\nis open").font(.host(46, .heavy)).tight(1.6).accessibilityLabel("The full set is open").accessibilityAddTraits(.isHeader)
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
            if await shop.restore() { withAnimation { isBought = true } } else { message = String(localized: "No active plan was found for this Apple Account.") }
            isBusy = false
        }
    }
}
