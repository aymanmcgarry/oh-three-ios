import SwiftUI

struct CameraOffScreen: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CameraLook.look(.pocket).art.resizable().scaledToFit().opacity(0.55).frame(maxWidth: .infinity, maxHeight: .infinity)
            Text("The camera is switched off").font(.host(46, .heavy)).tracking(-1.6).accessibilityAddTraits(.isHeader)
            Text("Turn it on in iPhone Settings, or use a photo you already have.").font(.host(18, .medium))
            Spacer().frame(height: 24)
            Button("Open iPhone Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                .buttonStyle(WideButton(back: .white, front: .brandBlue))
            OldPhotoButton(title: "Use a photo I have", style: WideButton(back: .white.opacity(0.2), front: .white), saved: {})
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.bottom, 16)
        .background(Color.brandBlue.ignoresSafeArea())
    }
}
