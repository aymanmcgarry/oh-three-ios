import SwiftUI

struct OptionsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsSettings = false

    var body: some View {
        @Bindable var prefs = model.prefs
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if model.camera.hasFlash {
                        OptionRow(symbol: "bolt.fill", title: "Flash") {
                            Choice(title: "Flash", answer: prefs.flash.label, selection: $prefs.flash) { ForEach(FlashMode.allCases, id: \.self) { Text($0.label) } }
                        }
                    }
                    OptionRow(symbol: "timer", title: "Self timer") {
                        Choice(title: "Self timer", answer: prefs.timer.label, selection: $prefs.timer) { ForEach(SelfTimer.allCases, id: \.self) { Text($0.label) } }
                    }
                    OptionRow(symbol: "plus.square.on.square", title: "The one after", detail: "A second picture just after the pose, once everyone relaxes. The light glows first.") {
                        Toggle("The one after", isOn: $prefs.oneAfter).labelsHidden()
                    }
                    OptionRow(symbol: "calendar", title: "Date stamp", detail: "Printed on the photo") {
                        Toggle("Date stamp", isOn: $prefs.stampOn).labelsHidden()
                    }
                    OptionRow(symbol: "calendar.badge.clock", title: "Year", detail: "Older years look rougher") {
                        Choice(title: "Year", answer: String(prefs.stampYear), selection: Binding(get: { prefs.stampYear }, set: model.chooseYear)) {
                            ForEach(DateStamp.years, id: \.self) { Text(String($0)) }
                        }
                        .accessibilityIdentifier("yearPicker")
                    }
                    if let stamp = prefs.stampText {
                        Text(stamp)
                            .font(.custom(StampArt.fontName, fixedSize: 44)).kerning(2)
                            .foregroundStyle(Color(uiColor: StampArt.color))
                            .shadow(color: Color(uiColor: StampArt.glow), radius: 8)
                            .frame(maxWidth: .infinity, minHeight: 96)
                            .background(.black, in: .rect(cornerRadius: 14))
                            .padding(.vertical, 14)
                            .environment(\.layoutDirection, .leftToRight)
                            .accessibilityLabel("Stamp example").accessibilityValue(stamp)
                    }
                    OptionRow(symbol: "photo.on.rectangle", title: "Keep a plain copy too", detail: "Saved to Photos next to the finished one") {
                        Toggle("Keep a plain copy too", isOn: $prefs.keepPlainCopy).labelsHidden().accessibilityIdentifier("plainCopy")
                    }
                    Button { showsSettings = true } label: {
                        OptionRow(symbol: "gearshape", title: "Settings", detail: "Your cameras, privacy, help") { Chevron() }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings")
                }
                .padding(.horizontal, 24)
            }
            .tint(.brandBlue)
            .background(.white)
            .safeAreaInset(edge: .top) {
                HStack {
                    Text("Options").font(.host(28, .heavy)).tight(0.8).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.host(16, .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 20).frame(height: 44).background(Color.brandBlue, in: .capsule)
                        .accessibilityIdentifier("done")
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.horizontal, 24).padding(.vertical, 14).background(.white)
            }
            .toolbar(.hidden)
        }
        .roomForArabic()
        .preferredColorScheme(.light)
        .presentationCornerRadius(28)
        .fullScreenCover(isPresented: $showsSettings) { SettingsScreen() }
        .onChange(of: showsSettings) { model.camera.cover(.settings, $1) }
        .onDisappear { if !showsSettings { model.camera.cover(.settings, false) } }
    }
}

/// The answer is plain text, and the menu lies over it. A Picker takes twice the room on iOS 27 once the page has moved, and squeezes the words beside it.
struct Choice<Value: Hashable, Rows: View>: View {
    let title: LocalizedStringKey
    let answer: String
    @Binding var selection: Value
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        HStack(spacing: 6) {
            Text(answer)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(Color.brandBlue).frame(minHeight: 44).accessibilityHidden(true)
        .overlay {
            Menu { Picker(title, selection: $selection, content: rows).pickerStyle(.inline).labelsHidden() } label: { Color.clear.contentShape(.rect) }
                .accessibilityLabel(title).accessibilityValue(answer)
        }
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.forward").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.quietInk) }
}

struct OptionRow<Control: View>: View {
    var symbol: String?
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    @ViewBuilder let control: () -> Control
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Very large text gets the control on its own line.
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(Color.brandBlue).frame(width: 26).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.host(17)).foregroundStyle(Color.ink)
                if let detail { Text(detail).font(.host(14, .medium)).foregroundStyle(Color.quietInk).fixedSize(horizontal: false, vertical: true) }
            }
            if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
            // One line for the answer, and the words beside it make room.
            control().font(.host(16, .bold)).fixedSize(horizontal: !textSize.isAccessibilitySize, vertical: false)
        }
        .padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .contentShape(.rect)
        .overlay(alignment: .bottom) { Color(hex: 0xDFE2EC).frame(height: 1) }
    }
}
