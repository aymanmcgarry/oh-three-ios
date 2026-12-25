import SwiftUI

/// The row of cameras. Swipe, or tap the one peeking in at the side.
struct CameraPicker: View {
    let selected: CameraLook
    let row: [CameraLook]
    let status: String
    var isLocked = false
    let choose: (CameraLook.ID) -> Void

    @State private var drag: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    /// The next camera waits on the right, or on the left in a language that reads that way.
    private var side: CGFloat { direction == .rightToLeft ? -1 : 1 }

    var body: some View {
        GeometryReader { space in
            let labelHeight: CGFloat = 54
            let big = min(space.size.width * 0.66, (space.size.height - labelHeight) * 1.9)
            let step = space.size.width * 0.58
            ZStack(alignment: .top) {
                ForEach(-2...2, id: \.self) { place in
                    let look = CameraLook.neighbour(of: selected.id, steps: place, in: row)
                    let offset = CGFloat(place) * step * side + drag
                    let away = min(1, abs(offset) / step)
                    let edge = big * look.artScale * (1 - 0.28 * away)
                    look.art.resizable().scaledToFit()
                        .frame(width: edge, height: edge)
                        .shadow(color: .black.opacity(0.28), radius: 12, y: 12)
                        .position(x: space.size.width / 2 + offset, y: (space.size.height - labelHeight) / 2)
                        .onTapGesture { if place != 0 { move(place, step) } }
                }
                VStack(spacing: 2) {
                    Text(selected.name).font(.host(20, .bold))
                    Text(status).font(.host(14)).monospacedDigit()
                }
                .environment(\.layoutDirection, direction)
                .foregroundStyle(selected.front)
                .frame(maxWidth: .infinity)
                .frame(height: labelHeight)
                .offset(y: space.size.height - labelHeight)
            }
            // Every distance in here is counted from the left, like the finger's.
            .environment(\.layoutDirection, .leftToRight)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 8)
                .onChanged { if !isLocked { drag = max(-step, min(step, $0.translation.width)) } }
                .onEnded { end in
                    guard !isLocked else { return }
                    let throwTo = end.predictedEndTranslation.width * side
                    if throwTo < -step * 0.4 { move(1, step) } else if throwTo > step * 0.4 { move(-1, step) } else { withAnimation(.snappy) { drag = 0 } }
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Camera")
        .accessibilityValue("\(selected.name), \(status)")
        .accessibilityIdentifier("cameraPicker")
        .accessibilityAdjustableAction { way in
            guard !isLocked else { return }
            choose(CameraLook.neighbour(of: selected.id, steps: way == .increment ? 1 : -1, in: row).id)
        }
        .sensoryFeedback(.selection, trigger: selected.id)
    }

    /// The new camera takes the middle spot at once, then the row slides from where the finger left it.
    private func move(_ places: Int, _ step: CGFloat) {
        guard !isLocked else { return }
        let start = drag + CGFloat(places) * step * side
        choose(CameraLook.neighbour(of: selected.id, steps: places, in: row).id)
        drag = reduceMotion ? 0 : start
        withAnimation(.snappy(duration: 0.3)) { drag = 0 }
    }
}
