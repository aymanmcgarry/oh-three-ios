import SwiftUI

extension Font {
    enum HostWeight: String { case medium = "Medium", semibold = "SemiBold", bold = "Bold", heavy = "ExtraBold" }
    static func host(_ size: CGFloat, _ weight: HostWeight = .semibold) -> Font {
        .custom("HostGrotesk-\(weight.rawValue)", size: size, relativeTo: .body)
    }
}

extension Color {
    init(_ c: CameraLook.RGB) { self.init(.sRGB, red: c.red, green: c.green, blue: c.blue) }
    init(hex: UInt32) { self.init(CameraLook.RGB(hex)) }
    static let brandBlue = Color(hex: 0x0A35EE)
    static let ink = Color(hex: 0x0B1020)
    static let quietInk = Color(hex: 0x4C5266)
    static let payOrange = Color(hex: 0xF04A18)
    static let payInk = Color(hex: 0x240700)
}

extension CameraLook {
    var back: Color { Color(backdrop) }
    var front: Color { Color(ink) }
    /// Small round buttons that sit on the backdrop.
    var tint: Color { usesLightInk ? .white.opacity(0.2) : .black.opacity(0.14) }
    /// The two tall cameras are drawn a little smaller, so the row looks even.
    var artScale: CGFloat { id == .flip || id == .web ? 0.83 : 1 }
    var art: Image { Image("camera-\(id.rawValue)") }
}

/// The big rounded button at the bottom of most screens.
struct WideButton: ButtonStyle {
    var back: Color
    var front: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.host(18, .bold))
            .multilineTextAlignment(.center)
            .foregroundStyle(front)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(back, in: .capsule)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct RoundIcon: View {
    let symbol: String
    var size: CGFloat = 44
    var back: Color = .black.opacity(0.45)
    var front: Color = .white
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(front)
            .frame(width: size, height: size)
            .background(back, in: .circle)
            .contentShape(.circle)
    }
}

struct SheetTitle: View {
    let title: String
    let close: () -> Void
    var dark = false
    var body: some View {
        HStack {
            Text(title).font(.host(32, .heavy)).tracking(-1).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) { RoundIcon(symbol: "xmark", back: dark ? .white.opacity(0.17) : Color(hex: 0xECEEF4), front: dark ? .white : .ink) }
                .accessibilityLabel("Close")
        }
        .foregroundStyle(dark ? .white : Color.ink)
        .padding(.leading, 24).padding(.trailing, 20).padding(.vertical, 8)
    }
}

/// The date in the corner of the live picture. Matches the one printed on photos.
struct StampText: View {
    let text: String
    let width: CGFloat
    var body: some View {
        let size = width * 0.072
        Text(text)
            .font(.custom(StampArt.fontName, fixedSize: size))
            .kerning(size * 0.036)
            .foregroundStyle(Color(uiColor: StampArt.color))
            .shadow(color: Color(uiColor: StampArt.glow), radius: size * 0.2)
            .padding(.trailing, size * 0.6).padding(.bottom, size * 0.45)
            .accessibilityLabel("Date stamp \(text)")
    }
}
