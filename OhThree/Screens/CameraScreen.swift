import SwiftUI

struct CameraScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showsOptions = false
    @State private var showsAlbum = false
    @State private var showsYears = false
    @State private var hasSeenYears = false
    /// The camera itself is laid out the same way in every language, like Apple's. Only its words follow this.
    @Environment(\.layoutDirection) private var direction

    private var look: CameraLook { model.look }
    private var isVideo: Bool { model.mode == .video }
    private var isBusy: Bool { model.camera.isRecording || model.isTaking || model.countdown != nil }

    var body: some View {
        GeometryReader { space in
            let whole = space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom
            // Always the true 3:4 picture. On short phones it gets narrower instead of being trimmed.
            let height = min(space.size.width * 4 / 3, whole - 300)
            let width = height * 3 / 4
            VStack(spacing: 0) {
                picture(width: width, height: height, top: space.safeAreaInsets.top).environment(\.layoutDirection, .leftToRight)
                CameraPicker(selected: look, row: CameraLook.all, status: model.status(for: look), isLocked: model.camera.isRecording || model.isTaking, choose: model.choose)
                    .padding(.top, 4)
                controls.environment(\.layoutDirection, .leftToRight).padding(.top, 10).padding(.bottom, max(space.safeAreaInsets.bottom, 14))
            }
            .frame(width: space.size.width, height: whole)
            .ignoresSafeArea()
        }
        .background(look.back.ignoresSafeArea())
        .animation(.easeOut(duration: 0.25), value: look.id)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .statusBarHidden()
        // Without this, the iPhone locks itself in the middle of a long clip.
        .onChange(of: isBusy) { if $1 { showsYears = false } }
        .onChange(of: model.camera.isRecording) { UIApplication.shared.isIdleTimerDisabled = $1 }
        .sheet(isPresented: $showsOptions) { OptionsSheet() }
        .fullScreenCover(isPresented: $showsAlbum) { AlbumScreen() }
        .onChange(of: showsAlbum) { model.camera.cover(.album, $1) }
    }

    private func picture(width: CGFloat, height: CGFloat, top: CGFloat) -> some View {
        ZStack {
            Color.black
            LivePicture(camera: model.camera) {
                defer { showsYears = false }
                return showsYears
            }
            if case .failed(let words) = model.camera.state {
                Button { Task { await model.camera.start() } } label: {
                    Text(words).environment(\.layoutDirection, direction).font(.host(17)).foregroundStyle(.white).multilineTextAlignment(.center).padding(32)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.7))
                }
            }
            if let left = model.countdown {
                Text("\(left)").font(.host(140, .heavy)).foregroundStyle(.white).shadow(radius: 12)
                    .contentTransition(.numericText(countsDown: true))
            }
            Color.white.opacity(model.isTaking && (!model.isOneMoreComing || model.isTakingOneAfter) ? 0.72 : 0).allowsHitTesting(false)
            if model.isOneMoreComing {
                Text("Hold on, one more").environment(\.layoutDirection, direction).font(.host(28, .heavy)).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                    .padding(.horizontal, 24).padding(.vertical, 14).background(.white, in: .capsule).padding(24)
                    .accessibilityIdentifier("oneMore")
            }
        }
        .overlay(alignment: .bottomTrailing) { date(width: width) }
        .overlay(alignment: .top) { topRow(spacing: width < 300 ? 4 : 8).padding(.horizontal, 14).padding(.top, max(top, 14)) }
        .frame(width: width, height: height)
        .clipped()
        .frame(maxWidth: .infinity)
    }

    /// Tap the date, slide to another year, and watch the picture age.
    @ViewBuilder private func date(width: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            if let stamp = model.prefs.stampText {
                if !hasSeenYears, !isBusy, model.prefs.picturesTaken < 2 {
                    Text("Tap the date to change the year").environment(\.layoutDirection, direction).font(.host(15, .bold)).foregroundStyle(Color.ink)
                        .multilineTextAlignment(.center).padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.white, in: .rect(cornerRadius: 18))
                        .padding(.horizontal, 14).allowsHitTesting(false)
                }
                Button { showsYears.toggle(); hasSeenYears = true } label: { StampText(text: stamp, width: width).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isBusy)
                    .accessibilityHint("Changes the year").accessibilityIdentifier("date")
            }
            if showsYears, !isBusy {
                YearDial(year: Binding(get: { model.prefs.stampYear }, set: model.chooseYear))
                    .padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
    }

    @ViewBuilder private func topRow(spacing: CGFloat) -> some View {
        if model.camera.isRecording {
            let seconds = Int(model.camera.clipSeconds)
            HStack(spacing: 8) {
                Circle().fill(.white).frame(width: 10, height: 10)
                Text(Duration.seconds(seconds), format: .time(pattern: .minuteSecond)).font(.host(17, .bold)).monospacedDigit()
            }
            .foregroundStyle(.white).padding(.horizontal, 14).frame(height: 36)
            .background(Color(hex: 0xC81824), in: .capsule)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Recording, \(seconds) seconds").accessibilityIdentifier("counter")
        } else {
            HStack(spacing: spacing) {
                if !isVideo, model.camera.hasFlash {
                    Button { model.prefs.flash = model.prefs.flash.next } label: {
                        RoundIcon(symbol: model.prefs.flash == .off ? "bolt.slash.fill" : model.prefs.flash == .auto ? "bolt.badge.automatic.fill" : "bolt.fill")
                    }
                    .accessibilityLabel("Flash").accessibilityValue(model.prefs.flash.label)
                }
                Button { model.prefs.timer = model.prefs.timer.next } label: {
                    if model.prefs.timer == .off {
                        RoundIcon(symbol: "timer")
                    } else {
                        Text("\(model.prefs.timer.rawValue)s").font(.host(16, .bold)).foregroundStyle(.black)
                            .frame(width: 44, height: 44).background(.white, in: .circle)
                    }
                }
                .accessibilityLabel("Self timer").accessibilityValue(model.prefs.timer.label)
                if !isVideo {
                    Button { model.prefs.oneAfter.toggle() } label: {
                        Text(verbatim: "+1").font(.host(16, .bold)).foregroundStyle(model.prefs.oneAfter ? Color.black : Color.white)
                            .strikethrough(!model.prefs.oneAfter)
                            .frame(width: 44, height: 44).background(model.prefs.oneAfter ? Color.white : Color.black.opacity(0.45), in: .circle)
                    }
                    .accessibilityLabel("The one after").accessibilityIdentifier("oneAfter")
                    .accessibilityValue(model.prefs.oneAfter ? "On" : "Off")
                }
                Button { showsOptions = true } label: { RoundIcon(symbol: "slider.horizontal.3") }
                    .accessibilityLabel("Options").accessibilityIdentifier("options")
                Spacer(minLength: 0)
                Button { model.camera.turnAround() } label: { RoundIcon(symbol: "arrow.triangle.2.circlepath") }
                    .accessibilityLabel("Turn camera around")
            }
            .disabled(model.countdown != nil || model.isTaking)
        }
    }

    private var controls: some View {
        HStack {
            // Gone while filming, not only see-through, because VoiceOver still finds those.
            if model.camera.isRecording { Color.clear.frame(width: 52, height: 52) } else { albumButton }
            Spacer()
            mainButton
            Spacer()
            if model.camera.isRecording { Color.clear.frame(width: 52, height: 52) } else { modeButton }
        }
        .padding(.horizontal, 30)
        .disabled(model.isTaking)
    }

    private var albumButton: some View {
        Button { showsAlbum = true } label: {
            Group {
                if let newest = model.album.newest {
                    Thumbnail(item: newest)
                } else {
                    Image(systemName: "photo").font(.system(size: 22, weight: .medium)).foregroundStyle(look.front)
                }
            }
            .frame(width: 52, height: 52).background(look.tint).clipShape(.rect(cornerRadius: 12))
        }
        .accessibilityLabel("Album").accessibilityIdentifier("album")
    }

    private var modeButton: some View {
        Button { model.mode = isVideo ? .photo : .video } label: {
            RoundIcon(symbol: isVideo ? "camera" : "video", size: 52, back: look.tint, front: look.front)
        }
        .accessibilityLabel(isVideo ? "Switch to photos" : "Switch to video").accessibilityIdentifier("mode")
    }

    private var mainButton: some View {
        Button(action: model.pressButton) {
            ZStack {
                Circle().strokeBorder(look.front, lineWidth: 4)
                Circle().fill(isVideo ? Color(hex: 0xE3222E) : .white).padding(8)
                if model.camera.isRecording {
                    RoundedRectangle(cornerRadius: 6).fill(.white).frame(width: 26, height: 26)
                }
            }
            .frame(width: 80, height: 80)
        }
        .buttonStyle(.plain)
        .disabled(model.camera.state != .running)
        .accessibilityLabel(model.camera.isRecording ? "Stop" : model.countdown != nil ? "Cancel timer" : isVideo ? "Start video" : "Take photo")
        .accessibilityIdentifier("mainButton")
        .sensoryFeedback(.impact, trigger: model.isTaking) { _, now in now }
    }
}
