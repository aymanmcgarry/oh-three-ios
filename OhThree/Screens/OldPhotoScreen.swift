import CoreImage
import SwiftUI

/// Gives a look to a photo the person already has. The original is never changed.
struct OldPhotoScreen: View {
    let picture: CIImage
    let saved: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var lookID: CameraLook.ID = .pocket
    @State private var before: UIImage?
    @State private var after: UIImage?
    @State private var split = 0.5
    @State private var isSaving = false
    @State private var payReason: AppModel.PayReason?

    @Environment(\.layoutDirection) private var direction

    private var edges: UIEdgeInsets { UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets ?? .zero }
    private var look: CameraLook { CameraLook.look(lookID) }
    /// Before comes first, which is on the right in a language that reads that way.
    private var startsRight: Bool { direction == .rightToLeft }

    var body: some View {
        VStack(spacing: 0) {
            comparison.frame(maxHeight: .infinity)
            CameraPicker(selected: look, row: CameraLook.all, status: model.status(for: look), isLocked: isSaving) { lookID = $0 }
                .frame(height: 210).padding(.top, 8)
            HStack(spacing: 12) {
                Button("Cancel") { dismiss() }.buttonStyle(WideButton(back: look.tint, front: look.front)).frame(width: 118)
                Button { save() } label: { if isSaving { ProgressView().tint(.white) } else { Text("Save a copy") } }
                    .buttonStyle(WideButton(back: look.usesLightInk ? .white : look.front, front: look.usesLightInk ? look.back : .white))
                    .disabled(isSaving || after == nil)
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // This opens while Apple's photo picker is still closing, and then iOS can forget to keep the clock and the bottom edge free. The window always knows.
        .padding(.top, max(20, edges.top) + WindowButtons.room).padding(.bottom, edges.bottom)
        .ignoresSafeArea()
        .background(look.back.ignoresSafeArea())
        .animation(.easeOut(duration: 0.25), value: lookID)
        .onAppear { lookID = model.look.id }
        .task(id: lookID) { await draw() }
        .fullScreenCover(item: $payReason) { reason in
            PayScreen(reason: reason, close: { lookID = .pocket; payReason = nil }, done: { payReason = nil })
        }
    }

    private var comparison: some View {
        GeometryReader { space in
            if let before, let after {
                let shape = before.size.width / before.size.height
                let width = min(space.size.width, space.size.height * shape), height = width / shape
                ZStack {
                    Image(uiImage: after).resizable()
                    Image(uiImage: before).resizable().mask(alignment: startsRight ? .trailing : .leading) { Rectangle().frame(width: width * split) }
                    Rectangle().fill(.white).frame(width: 4).position(x: width * (startsRight ? 1 - split : split), y: height / 2)
                    HStack { corner("Before"); Spacer(); corner("After") }.environment(\.layoutDirection, direction).padding(16).frame(maxHeight: .infinity, alignment: .top) // The date is at the bottom.
                }
                .frame(width: width, height: height)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { split = max(0.02, min(0.98, startsRight ? 1 - $0.location.x / width : $0.location.x / width)) })
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Your photo, before and after").accessibilityIdentifier("comparison")
            } else {
                ProgressView().tint(look.front).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// Not called tag: SwiftUI has a tag(_:) of its own, and for a plain word Swift would pick that one, which puts this whole screen inside itself forever.
    private func corner(_ words: LocalizedStringKey) -> some View {
        Text(words).font(.host(15, .bold)).foregroundStyle(Color.ink).padding(.horizontal, 14).frame(height: 34).background(.white, in: .capsule)
    }

    private func draw() async {
        let recipe = look.recipe.taken(in: model.prefs.stampYear), picture = picture, needsBefore = before == nil
        let made = await Task.detached(priority: .userInitiated) { () -> (UIImage?, UIImage?) in
            let renderer = LookRenderer.shared
            func image(_ ci: CIImage) -> UIImage? {
                renderer.context.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: LookRenderer.colorSpace).map { UIImage(cgImage: $0) }
            }
            return (needsBefore ? image(LookRenderer.resized(picture, longEdge: 1200)) : nil, image(renderer.apply(recipe, to: picture)))
        }.value
        guard !Task.isCancelled else { return }
        if let first = made.0 { before = first }
        after = made.1
    }

    private func save() {
        isSaving = true
        Task {
            if !look.isFree { await model.purchases.refreshIfNeeded() }
            if !model.access(to: look).isAllowed { payReason = .triesUsed(lookID) } else if await model.saveCopy(of: picture, look: look) { dismiss(); saved() }
            isSaving = false
        }
    }
}
