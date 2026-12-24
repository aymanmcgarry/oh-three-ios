import StoreKit
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsPay = false
    @State private var showsPrivacy = false
    @State private var managesPlan = false
    @State private var restoreAnswer: String?
    @State private var isRestoring = false

    private var plan: (title: String, detail: String) {
        switch model.purchases.plan {
        case .yearly: ("Yearly", "All ten cameras and video. Tap to change or cancel.")
        case .once: ("Paid once", "All ten cameras and video, for good")
        case nil: ("Free", "3 cameras")
        }
    }

    var body: some View {
        @Bindable var prefs = model.prefs
        VStack(spacing: 0) {
            SheetTitle(title: "Settings", close: { dismiss() })
            ScrollView {
                VStack(spacing: 0) {
                    Button { if model.purchases.plan == .yearly { managesPlan = true } } label: {
                        OptionRow(title: "Your plan", detail: plan.detail) { Text(plan.title).foregroundStyle(Color.brandBlue) }
                    }
                    if !model.purchases.isPaid {
                        Button { showsPay = true } label: { OptionRow(title: "See all ten cameras") { Chevron() } }
                    }
                    Button { restore() } label: {
                        OptionRow(title: "Restore purchase") { if isRestoring { ProgressView() } else { Chevron() } }
                    }
                    .disabled(isRestoring)
                    OptionRow(title: "Camera sounds", detail: "Some countries always play the shutter sound") {
                        Toggle("Camera sounds", isOn: $prefs.sounds).labelsHidden().tint(.brandBlue)
                    }
                    Button { showsPrivacy = true } label: { OptionRow(title: "Privacy") { Chevron() } }
                    Link(destination: AppInfo.termsURL) { OptionRow(title: "Terms") { Chevron() } }
                    if let email = AppInfo.supportEmail, let url = URL(string: "mailto:\(email)") {
                        Link(destination: url) { OptionRow(title: "Contact us") { Chevron() } }
                    }
                    Text("There is no account and nothing to sign out of. Your photos stay on this phone.")
                        .font(.host(15, .medium)).foregroundStyle(Color.quietInk)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
            }
        }
        .background(.white)
        .preferredColorScheme(.light)
        .fullScreenCover(isPresented: $showsPay) { PayScreen(reason: .asked, close: { showsPay = false }, done: { showsPay = false }) }
        .sheet(isPresented: $showsPrivacy) { PrivacyScreen() }
        .manageSubscriptionsSheet(isPresented: $managesPlan)
        .alert(restoreAnswer ?? "", isPresented: Binding(get: { restoreAnswer != nil }, set: { if !$0 { restoreAnswer = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func restore() {
        isRestoring = true
        Task {
            restoreAnswer = await model.purchases.restore() ? "All ten cameras are yours again." : "No purchase was found for this Apple Account."
            isRestoring = false
        }
    }
}

struct PrivacyScreen: View {
    @Environment(\.dismiss) private var dismiss
    private let points = [
        ("Your photos stay on your phone.", "The app has no server. It cannot send your photos, videos or location anywhere."),
        ("No account, no ads, no tracking.", "The app collects nothing about you, and there are no other companies’ tools inside it."),
        ("What it asks for, and why.", "The camera, to take pictures. The microphone, only when you start a video. Adding to Photos, so your pictures are saved there. It cannot look at the photos you already have. You choose old ones yourself, one at a time."),
        ("Payments go through Apple.", "The app learns only whether you have paid. It never sees your name or card."),
        ("Deleting.", "Deleting the app removes its album and settings. Copies in your Photos app stay."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "Privacy", close: { dismiss() }).padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(points, id: \.0) { point in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(point.0).font(.host(18, .bold)).foregroundStyle(Color.ink)
                            Text(point.1).font(.host(16, .medium)).foregroundStyle(Color.quietInk)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }
        }
        .background(.white)
        .preferredColorScheme(.light)
    }
}
