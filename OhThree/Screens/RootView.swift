import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let _ = trace("root draws: finished \(model.finished?.id ?? "none"), pay \(model.payReason?.id ?? "none")")
        ZStack {
            Group {
                if !model.prefs.hasStarted {
                    WelcomeScreen()
                } else if model.camera.state == .refused {
                    CameraOffScreen()
                } else {
                    CameraScreen()
                }
            }
            // The finished picture covers all of it, so VoiceOver shouldn't read what is behind.
            .accessibilityHidden(model.finished != nil)
            if let finished = model.finished {
                ResultScreen(finished: finished).accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).transition(.move(edge: .bottom))
            }
            if let next = model.headsUp {
                HeadsUpCard(next: next, goAhead: model.continueAfterHeadsUp).transition(.opacity)
            }
        }
        .belowWindowButtons()
        #if DEBUG && targetEnvironment(simulator)
        .onAppear { TouchNotes.start() }
        #endif
        .onChange(of: model.finished != nil) { model.camera.cover(.finishedPicture, $1) }
        .onChange(of: model.payReason != nil) { model.camera.cover(.prices, $1) }
        .animation(.snappy(duration: 0.3), value: model.finished?.id)
        .animation(.snappy(duration: 0.2), value: model.headsUp)
        .fullScreenCover(item: $model.payReason) { reason in
            PayScreen(reason: reason, close: model.keepFreeCameras, done: { model.payReason = nil })
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.problem ?? "") }
    }
}
