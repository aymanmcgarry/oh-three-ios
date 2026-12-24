import SwiftUI

/// Slides through the years. The live picture behind it ages along.
struct YearDial: View {
    @Binding var year: Int

    var body: some View {
        HStack(spacing: 12) {
            end(DateStamp.years[0])
            Slider(value: Binding(get: { Double(year) }, set: { year = Int($0.rounded()) }),
                   in: Double(DateStamp.years[0])...Double(DateStamp.years[DateStamp.years.count - 1]), step: 1) { Text("Year") }
                .tint(.brandBlue)
                .accessibilityValue(Text(verbatim: String(year)))
                .accessibilityIdentifier("year")
            end(DateStamp.years[DateStamp.years.count - 1])
        }
        .padding(.horizontal, 18).frame(height: 56)
        .background(.white, in: .capsule)
        .environment(\.colorScheme, .light)
        .sensoryFeedback(.selection, trigger: year)
    }

    private func end(_ year: Int) -> some View {
        Text(verbatim: String(year)).font(.host(15, .bold)).monospacedDigit().foregroundStyle(Color.ink).accessibilityHidden(true)
    }
}
