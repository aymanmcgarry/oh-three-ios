import SwiftUI

/// Says what iPhone is about to ask and why. One button, because iPhone's own question holds the choice.
struct HeadsUpCard: View {
    let next: AppModel.HeadsUp
    let goAhead: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                switch next {
                case .photos:
                    Text("Next, your iPhone asks about Photos").font(.host(24, .heavy)).accessibilityAddTraits(.isHeader)
                    Text("That is how your pictures get saved there. The app can’t see your other photos.")
                case .sound:
                    Text("Next, your iPhone asks about the microphone").font(.host(24, .heavy)).accessibilityAddTraits(.isHeader)
                    Text("It records the sound in your videos. Without it, they are silent.")
                }
            }
            .font(.host(17, .medium))
            .fixedSize(horizontal: false, vertical: true)
            Button("Continue", action: goAhead)
                .buttonStyle(WideButton(back: .brandBlue, front: .white)).padding(.top, 8)
                .accessibilityIdentifier("goAhead")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(Color.ink)
        .padding(24)
        .frame(maxWidth: 480)
        .background(.white, in: .rect(cornerRadius: 32))
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Color.black.opacity(0.55).ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}
