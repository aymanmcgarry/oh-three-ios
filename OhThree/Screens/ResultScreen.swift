import StoreKit
import SwiftUI

struct ResultScreen: View {
    let finished: AppModel.Finished
    @Environment(AppModel.self) private var model
    @Environment(\.requestReview) private var requestReview
    @State private var open: Album.Item?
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
            if let after = finished.after {
                Pair(pose: finished.item, after: after, open: { open = $0 })
            } else {
                ItemView(item: finished.item)
                    .shadow(color: .black.opacity(0.35), radius: 20, y: 14)
                    .frame(maxHeight: .infinity)
            }
            HStack(spacing: 16) {
                look.art.resizable().scaledToFit().frame(width: 150 * look.artScale, height: 150 * look.artScale).frame(width: 116, height: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Text(look.name).font(.host(20, .bold))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if finished.saving == .saved { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)) }
                        Text(savedLine).font(.host(15)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                DeleteButton(items: finished.items, deleted: {}) { side("trash") }
                Button(finished.item.isVideo ? "Next clip" : "Next photo", action: model.leaveResult)
                    .accessibilityIdentifier("next")
                    .buttonStyle(WideButton(back: look.usesLightInk ? .white : look.front, front: look.usesLightInk ? look.back : .white))
                ShareLink(items: finished.items.map(\.url)) { side("square.and.arrow.up") }.accessibilityLabel("Share")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(look.front)
        .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 16)
        .background(look.back.ignoresSafeArea())
        .fullScreenCover(item: $open) { ItemScreen(item: $0) }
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

/// The pose, and the picture a moment after it. They sit corner to corner, each with its name in the free corner beside it.
private struct Pair: View {
    let pose, after: Album.Item
    let open: (Album.Item) -> Void

    var body: some View {
        GeometryReader { space in
            let width = min(space.size.width * 0.62, space.size.height * 0.49 * 3 / 4) // The second one stays clear of the date on the first.
            let beside = space.size.width - width - 12
            ZStack {
                name("The pose", width: beside, side: .leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                name("The one after", width: beside, side: .trailing).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                picture(pose, "The pose", width: width).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                picture(after, "The one after", width: width).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func name(_ words: LocalizedStringKey, width: CGFloat, side: HorizontalAlignment) -> some View {
        Text(words).font(.host(20, .bold)).multilineTextAlignment(side == .leading ? .leading : .trailing).minimumScaleFactor(0.7)
            .padding(.vertical, 6)
            .frame(width: max(width, 0), alignment: side == .leading ? .leading : .trailing)
            .accessibilityHidden(true)
    }

    private func picture(_ item: Album.Item, _ words: LocalizedStringKey, width: CGFloat) -> some View {
        Button { open(item) } label: {
            Thumbnail(item: item, edge: 1200, fits: true).frame(width: width, height: width * 4 / 3)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words).accessibilityIdentifier(item.id == pose.id ? "firstPicture" : "secondPicture")
    }
}
