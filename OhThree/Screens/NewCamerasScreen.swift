import SwiftUI

/// The month's new camera, and the ones after it. Everything listed is already inside the app.
struct NewCamerasScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var calendar: CameraCalendar { model.calendar }
    private var earlier: [CameraLook] { calendar.added.filter { $0 != calendar.newThisMonth }.reversed() }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "New cameras", close: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("A new camera comes out on the 1st of each month. You get 3 free tries with each one, and the monthly plan opens them all.")
                        .font(.host(16, .medium)).foregroundStyle(Color.quietInk).padding(.bottom, 20)
                    if let new = calendar.newThisMonth {
                        title("New this month")
                        card(new)
                    }
                    if !calendar.coming.isEmpty {
                        title("Coming")
                        ForEach(calendar.coming) { row($0) }
                    }
                    if !earlier.isEmpty {
                        title("Out now")
                        ForEach(earlier) { row($0) }
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
        .background(.white)
        .preferredColorScheme(.light)
    }

    private func title(_ words: LocalizedStringKey) -> some View {
        Text(words).font(.host(20, .bold)).foregroundStyle(Color.ink).padding(.top, 12).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
    }

    private func card(_ look: CameraLook) -> some View {
        VStack(spacing: 4) {
            look.art.resizable().scaledToFit().frame(height: 210 * look.artScale).accessibilityHidden(true)
            Text(look.name).font(.host(24, .heavy)).tracking(-0.5)
            Text(look.about).font(.host(16, .medium)).multilineTextAlignment(.center)
        }
        .foregroundStyle(look.front)
        .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 24)
        .background(look.back, in: .rect(cornerRadius: 24))
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
    }

    private func row(_ look: CameraLook) -> some View {
        HStack(spacing: 16) {
            look.art.resizable().scaledToFit().frame(width: 72 * look.artScale, height: 72 * look.artScale)
                .frame(width: 76, height: 64).background(look.back, in: .rect(cornerRadius: 14)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(look.name).font(.host(17, .bold)).foregroundStyle(Color.ink)
                Text(look.about).font(.host(14, .medium)).foregroundStyle(Color.quietInk)
            }
            Spacer(minLength: 0)
            if let month = CameraCalendar.month(of: look) { Text(month.name).font(.host(15, .bold)).foregroundStyle(Color.brandBlue) }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

private extension CameraLook {
    /// One line on what its pictures look like.
    var about: LocalizedStringKey {
        switch id {
        case .handheld: "Four shades of green, in big square dots"
        case .rose: "Soft, pink and glowing"
        case .keychain: "Tiny, loud and a bit rough"
        case .sepia: "Warm brown, like an old print"
        case .scope: "Green, like a night scope"
        case .splash: "Cool, clear and poolside"
        default: ""
        }
    }
}
