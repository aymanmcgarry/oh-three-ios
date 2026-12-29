import StoreKit
import SwiftUI

struct SettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showsPay = false
    @State private var showsPrivacy = false
    @State private var restoreAnswer: String?
    @State private var isRestoring = false
    @State private var planPageAsked: Date?

    var body: some View {
        @Bindable var prefs = model.prefs
        VStack(spacing: 0) {
            SheetTitle(title: "Settings", close: { dismiss() })
            ScrollView {
                VStack(spacing: 0) {
                    OptionRow(title: "Your cameras", detail: planWords) {
                        Text(model.purchases.isPaid ? "Monthly plan" : "Free").foregroundStyle(Color.brandBlue)
                    }
                    if !model.purchases.isPaid {
                        Button { showsPay = true } label: { OptionRow(title: "See all cameras") { Chevron() } }.accessibilityIdentifier("seeAll")
                    }
                    if model.purchases.plan != .none {
                        Button { managePlan() } label: { OptionRow(title: "Manage or cancel plan") { Chevron() } }
                    }
                    Button { restore() } label: {
                        OptionRow(title: "Restore purchase") { if isRestoring { ProgressView() } else { Chevron() } }
                    }
                    .disabled(isRestoring)
                    OptionRow(title: "Camera sounds", detail: "Some countries always play the shutter sound") {
                        Toggle("Camera sounds", isOn: $prefs.sounds).labelsHidden().tint(.brandBlue)
                    }
                    Button { showsPrivacy = true } label: { OptionRow(title: "Privacy") { Chevron() } }.accessibilityIdentifier("privacy")
                    Link(destination: AppInfo.termsURL) { OptionRow(title: "Terms") { Chevron() } }
                    Link(destination: AppInfo.helpURL) { OptionRow(title: "Help") { Chevron() } }
                    Link(destination: AppInfo.feedbackURL) { OptionRow(title: "Send feedback", detail: "Questions, problems, ideas") { Chevron() } }
                    Text("There is no account and nothing to sign out of. Your photos stay on this phone.")
                        .font(.host(15, .medium)).foregroundStyle(Color.quietInk)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
            }
        }
        .belowWindowButtons()
        .roomForArabic()
        .background(.white)
        .preferredColorScheme(.light)
        .fullScreenCover(isPresented: $showsPay) { PayScreen(reason: .asked, close: { showsPay = false }, done: { showsPay = false }) }
        .sheet(isPresented: $showsPrivacy) { PrivacyScreen() }
        .alert(restoreAnswer ?? "", isPresented: Binding(get: { restoreAnswer != nil }, set: { if !$0 { restoreAnswer = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var planWords: LocalizedStringKey {
        func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
        return switch model.purchases.plan {
        case .none: "3 cameras, with photos and video"
        case .renews(let date?): "Every camera. Renews \(day(date))"
        case .renews(nil): "Every camera, renews monthly"
        case .ends(let date?): "Every camera until \(day(date)). It won’t renew"
        case .ends(nil): "Every camera. Cancelled"
        case .paymentProblem(stillOpen: true): "Apple couldn’t take your last payment. Your cameras are still open for now"
        case .paymentProblem(stillOpen: false): "Apple couldn’t take your last payment. Update it under Manage or cancel plan"
        }
    }

    /// Apple's page over this one. When iOS can't show it, the same page opens outside the app, so that nobody is kept from cancelling.
    /// On iOS 27 Apple's page sometimes doesn't come, without an error. Then this button is still free, and a second press opens the page outside.
    private func managePlan() {
        if let planPageAsked {
            trace("plan page: pressed again")
            if Date.now.timeIntervalSince(planPageAsked) > 3 { openURL(AppInfo.plansURL) }
            return
        }
        planPageAsked = .now
        Task {
            defer { planPageAsked = nil }
            let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            trace("plan page: asked, scene \(scene != nil)")
            do {
                guard let scene else { throw CancellationError() }
                #if targetEnvironment(simulator)
                // For the tests: Apple's page never comes, or iOS says that it can't.
                if ProcessInfo.processInfo.arguments.contains("-planPageStays") { try await Task.sleep(for: .seconds(600)) }
                if ProcessInfo.processInfo.arguments.contains("-planPageFails") { throw CancellationError() }
                #endif
                try await AppStore.showManageSubscriptions(in: scene)
                trace("plan page: came back")
            } catch StoreKitError.userCancelled {
                trace("plan page: closed")
            } catch {
                trace("plan page: \(error)")
                openURL(AppInfo.plansURL)
            }
            await model.purchases.refresh()
        }
    }

    private func restore() {
        isRestoring = true
        Task {
            restoreAnswer = await model.purchases.restore() ? String(localized: "Your plan is active, and every camera is open.") : String(localized: "No active plan was found for this Apple Account.")
            isRestoring = false
        }
    }
}

struct PrivacyScreen: View {
    @Environment(\.dismiss) private var dismiss
    private let points: [(LocalizedStringKey, LocalizedStringKey)] = [
        ("Your photos stay on your phone.", "The app has no server. It cannot send your photos, videos or location anywhere."),
        ("No account, no ads, no tracking.", "The app collects nothing about you, and there are no other companies’ tools inside it."),
        ("What it asks for, and why.", "The camera, to take pictures. The microphone, only when you start a video. Adding to Photos, so your pictures are saved there. It cannot look at the photos you already have. You choose old ones yourself, one at a time."),
        ("Payments go through Apple.", "The app learns only whether your plan is active. It never sees your name or card."),
        ("Deleting the app.", "This removes its album and settings. Copies in your Photos app stay."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "Privacy", close: { dismiss() }).padding(.top, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(points.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(points[index].0).font(.host(18, .bold)).foregroundStyle(Color.ink)
                            Text(points[index].1).font(.host(16, .medium)).foregroundStyle(Color.quietInk)
                        }
                    }
                    Link("Read this on our website", destination: AppInfo.privacyURL)
                        .font(.host(16, .bold)).foregroundStyle(Color.brandBlue).frame(minHeight: 44)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }
        }
        .roomForArabic()
        .background(.white)
        .preferredColorScheme(.light)
    }
}
