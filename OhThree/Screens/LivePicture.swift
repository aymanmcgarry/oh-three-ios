import SwiftUI

/// The live picture and everything done with a finger on it: pinch to zoom, tap to focus,
/// then slide up or down to make it brighter or darker.
struct LivePicture: View {
    let camera: CameraController
    /// Gets the first say on a tap. True means the tap is used up.
    let tapped: () -> Bool
    @State private var spot: CGPoint?
    @State private var taps = 0
    @State private var zoomBefore: Double?
    @State private var brightnessBefore: Double?

    var body: some View {
        GeometryReader { space in
            LiveView(camera: camera)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Live picture")
                .accessibilityValue(Text(verbatim: Self.words(for: camera.zoom)))
                .accessibilityAdjustableAction { way in camera.setZoom(camera.zoom + (way == .increment ? 0.5 : -0.5)) }
                .accessibilityAction(named: "Brighter") { camera.setBrightness(camera.brightness + 0.5) }
                .accessibilityAction(named: "Darker") { camera.setBrightness(camera.brightness - 0.5) }
                .gesture(SpatialTapGesture().onEnded { aim(at: $0.location, in: space.size) })
                .simultaneousGesture(pinch)
                .simultaneousGesture(slide(over: space.size.height))
            if let spot { FocusMark(brightness: camera.brightness).position(spot).allowsHitTesting(false) }
        }
        .task(id: taps) {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled, brightnessBefore == nil { spot = nil }
        }
        .onChange(of: camera.position) { spot = nil }
        .overlay(alignment: .bottomLeading) {
            if camera.zoom > 1.04 {
                Button { camera.setZoom(1) } label: {
                    Text(verbatim: Self.words(for: camera.zoom)).font(.host(15, .bold)).monospacedDigit().foregroundStyle(.black)
                        .padding(.horizontal, 12).frame(minWidth: 56, minHeight: 44).background(.white, in: .capsule)
                }
                .accessibilityIdentifier("zoom")
                .accessibilityHint("Goes back to no zoom")
                .padding(14)
            }
        }
    }

    private func aim(at place: CGPoint, in size: CGSize) {
        guard !tapped() else { return }
        camera.aim(at: CGPoint(x: place.x / size.width, y: place.y / size.height))
        spot = place
        taps += 1
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { pinch in
                let start = zoomBefore ?? camera.zoom
                zoomBefore = start
                spot = nil
                camera.setZoom(start * Double(pinch.magnification))
            }
            .onEnded { _ in zoomBefore = nil }
    }

    /// Only counts while the square is showing. The whole height of the picture is worth four steps of light.
    private func slide(over height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { drag in
                guard spot != nil, zoomBefore == nil else { return }
                let start = brightnessBefore ?? camera.brightness
                brightnessBefore = start
                camera.setBrightness(start - Double(drag.translation.height / height) * 4)
            }
            .onEnded { _ in brightnessBefore = nil; taps += 1 }
    }

    static func words(for zoom: Double) -> String { zoom.formatted(.number.precision(.fractionLength(1))) + "×" }
}

/// A square where the camera is looking, with a small sun that moves up and down with the light.
private struct FocusMark: View {
    let brightness: Double
    var body: some View {
        RoundedRectangle(cornerRadius: 6).strokeBorder(.white, lineWidth: 2).frame(width: 74, height: 74)
            .overlay(alignment: .trailing) {
                Image(systemName: "sun.max.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    .offset(x: 28, y: -brightness * 18)
            }
            .shadow(color: .black.opacity(0.55), radius: 3)
            .accessibilityHidden(true)
    }
}
