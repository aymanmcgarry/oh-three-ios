import CoreText
import SwiftUI

extension Font {
    enum HostWeight: String { case medium = "Medium", semibold = "SemiBold", bold = "Bold", heavy = "ExtraBold" }
    static func host(_ size: CGFloat, _ weight: HostWeight = .semibold) -> Font {
        .custom("\(Arabic.isOn ? "Alexandria" : "HostGrotesk")-\(weight.rawValue)", size: size, relativeTo: .body)
    }
}

/// Host Grotesk has no Arabic letters, so Arabic gets a typeface of its own.
enum Arabic {
    /// True when the app itself runs in Arabic, and not just the phone. The files are left out until Arabic is released.
    static let isOn: Bool = {
        guard Bundle.main.preferredLocalizations.first?.hasPrefix("ar") == true else { return false }
        let files = (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []).filter { $0.lastPathComponent.hasPrefix("Alexandria") }
        for file in files { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
        return !files.isEmpty
    }()
}

extension Text {
    /// Pulls large letters closer together. Not in Arabic, where that breaks the joins between them.
    func tight(_ amount: CGFloat) -> Text { Arabic.isOn ? self : tracking(-amount) }
}

/// Dots and marks of Arabic letters reach above and below the line that the typeface claims, and iOS cuts them off there. This only makes the drawing area taller.
/// Not wider: from right to left, room at the sides also moves the words.
private struct RoomyText: TextRenderer {
    var displayPadding: EdgeInsets { EdgeInsets(top: 24, leading: 0, bottom: 24, trailing: 0) }
    func draw(layout: Text.Layout, in context: inout GraphicsContext) { for line in layout { context.draw(line) } }
}

extension View {
    /// Goes on every screen and sheet. Changes nothing outside Arabic.
    @ViewBuilder func roomForArabic() -> some View { if Arabic.isOn { textRenderer(RoomyText()) } else { self } }
}

extension String {
    /// iOS wraps each part of a sentence in invisible marks. A line that starts with one is laid out left to right, also in Arabic.
    var withoutMarks: String { filter { !"\u{2068}\u{2069}".contains($0) } }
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
    var artScale: CGFloat { isTall ? 0.83 : 1 }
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
            .onChange(of: configuration.isPressed) { trace("wide button pressed: \($1)") }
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
    let title: LocalizedStringKey
    let close: () -> Void
    var dark = false
    var body: some View {
        HStack {
            Text(title).font(.host(32, .heavy)).tight(1).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) { RoundIcon(symbol: "xmark", back: dark ? .white.opacity(0.17) : Color(hex: 0xECEEF4), front: dark ? .white : .ink) }
                .accessibilityLabel("Close").accessibilityIdentifier("close")
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(dark ? .white : Color.ink)
        .padding(.leading, 24).padding(.trailing, 20).padding(.vertical, 8)
    }
}

/// The date in the corner of the live picture, drawn by the same code that prints it on photos.
/// Only as big as the date itself, so the rest of the picture stays free for a finger.
struct StampText: View {
    let text: String
    let width: CGFloat
    @Environment(\.displayScale) private var scale
    var body: some View {
        Image(uiImage: StampArt.picture(text, size: CGSize(width: width * 0.46, height: max(48, width * 0.15)), scale: scale, point: width * StampArt.share))
            .accessibilityLabel("Date stamp \(text)")
    }
}

/// How much the phone itself takes at each side of the screen, also where a parent view already made room for it.
enum ScreenEdges {
    @MainActor static var now: UIEdgeInsets {
        UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets ?? .zero
    }
    /// The iPhone Duo's cover screen has its clock at the right side.
    @MainActor static var hasSideClock: Bool { now.right > 0 }
}

/// On an iPad this app opens in a window, and iPadOS 26 and later put three window buttons on top of its top left corner.
enum WindowButtons {
    @MainActor static let room: CGFloat = {
        guard #available(iOS 26, *) else { return 0 }
        // An iPhone app on an iPad is told that it runs on a phone, but the model still says iPad.
        return UIDevice.current.model.hasPrefix("iPad") ? 34 : 0
    }()
}

extension View {
    /// Starts the screen below the window buttons. Changes nothing on an iPhone.
    func belowWindowButtons() -> some View { safeAreaPadding(.top, WindowButtons.room) }
}
