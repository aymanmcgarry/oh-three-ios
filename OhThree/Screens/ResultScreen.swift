import StoreKit
import SwiftUI

struct ResultScreen: View {
    let finished: AppModel.Finished
    @Environment(AppModel.self) private var model
    @Environment(\.requestReview) private var requestReview
    private var look: CameraLook { finished.look }

    private var savedLine: String {
        let base = switch finished.saving {
        case .working: String(localized: "Saving")
        case .saved: String(localized: "Saved to Photos")
        case .albumOnly: String(localized: "Kept in this app’s album")
        }
        return finished.note.map { finished.saving == .working ? $0 : String(localized: "\(base). \($0)", comment: "Saved to Photos. That was free try 1 of 3.") } ?? base
    }

    var body: some View {
        VStack(spacing: 20) {
            ItemView(item: finished.item)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 14)
                .frame(maxHeight: .infinity)
            HStack(spacing: 16) {
                look.art.resizable().scaledToFit().frame(width: 150 * look.artScale, height: 150 * look.artScale).frame(width: 116, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(look.name).font(.host(20, .bold))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if finished.saving == .saved { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                        Text(savedLine).font(.host(15))
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                DeleteButton(item: finished.item, deleted: {}) { side("trash") }
                Button(finished.item.isVideo ? "Next clip" : "Next photo", action: model.leaveResult)
                    .accessibilityIdentifier("next")
                    .buttonStyle(WideButton(back: look.usesLightInk ? .white : look.front, front: look.usesLightInk ? look.back : .white))
                ShareLink(item: finished.item.url) { side("square.and.arrow.up") }.accessibilityLabel("Share")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(look.front)
        .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 16)
        .background(look.back.ignoresSafeArea())
        // Apple's own question, and Apple decides whether it really shows.
        .task(id: finished.saving) {
            guard finished.saving == .saved, model.takeRatingMoment() else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { requestReview() }
        }
    }

    private func side(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 21, weight: .semibold)).foregroundStyle(look.front)
            .frame(width: 72, height: 60).background(look.tint, in: .capsule).contentShape(.capsule)
    }
}
