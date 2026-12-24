import SwiftUI

/// Shown once. The camera question comes up on top of it.
struct WelcomeScreen: View {
    @Environment(AppModel.self) private var model
    @State private var isStarting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("It’s 2003 again.")
                .font(.host(62, .heavy)).tracking(-2.2)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Text("Digital cameras from the early 2000s, and a new one every month. Three are free for good.")
                .font(.host(18, .medium))
                .frame(maxWidth: 310, alignment: .leading)
            Spacer()
            Text("Next, your iPhone asks about the camera.").font(.host(16, .medium)).frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
            Button("Continue") {
                isStarting = true
                Task { await model.startShooting(); isStarting = false }
            }
            .buttonStyle(WideButton(back: .white, front: .brandBlue))
            .disabled(isStarting)
            .accessibilityIdentifier("start")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 16)
        .background { Color.brandBlue.overlay { Image("hero").resizable().scaledToFill() }.clipped().ignoresSafeArea() }
    }
}
