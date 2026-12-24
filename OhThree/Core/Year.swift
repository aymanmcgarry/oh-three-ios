import Foundation

/// The picture gets worse the further back the year goes, the way real cameras did.
/// 2003 is the year the cameras were tuned for, so it changes nothing.
extension CameraLook.Recipe {
    func taken(in year: Int) -> CameraLook.Recipe {
        var aged = self
        let year = min(max(year, DateStamp.years[0]), DateStamp.years[DateStamp.years.count - 1])
        // 0 in 2003, 1 at the end of the row.
        let older = max(0, Double(DateStamp.defaultYear - year) / Double(DateStamp.defaultYear - DateStamp.years[0]))
        let newer = max(0, Double(year - DateStamp.defaultYear) / Double(DateStamp.years[DateStamp.years.count - 1] - DateStamp.defaultYear))

        aged.longEdge = longEdge * (1 - 0.55 * older + 0.4 * newer)
        aged.jpegQuality = min(0.92, jpegQuality * (1 - 0.45 * older + 0.25 * newer))
        // A clean or colorless camera stays that way.
        if grain > 0 { aged.grain = grain * (1 - 0.7 * newer) + 4 * older }
        if colorNoise > 0 { aged.colorNoise = colorNoise * (1 - 0.7 * newer) + 4.5 * older }
        aged.bloom = bloom * (1 + 0.8 * older - 0.4 * newer)
        aged.saturation = saturation * (1 - 0.14 * older)
        return aged
    }
}
