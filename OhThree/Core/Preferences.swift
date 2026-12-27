import Foundation
import Observation

enum FlashMode: String, CaseIterable {
    case auto, on, off
    var label: String {
        switch self { case .auto: String(localized: "Auto"); case .on: String(localized: "On"); case .off: String(localized: "Off") }
    }
    var next: FlashMode {
        switch self { case .auto: .on; case .on: .off; case .off: .auto }
    }
}

enum SelfTimer: Int, CaseIterable {
    case off = 0, three = 3, ten = 10
    var label: String { self == .off ? String(localized: "Off") : String(localized: "\(rawValue) seconds") }
    var next: SelfTimer {
        switch self { case .off: .three; case .three: .ten; case .ten: .off }
    }
}

/// Everything the person can choose, remembered between launches.
@Observable
final class Preferences {
    @ObservationIgnored private let defaults: UserDefaults

    var look: CameraLook.ID { didSet { defaults.set(look.rawValue, forKey: "look") } }
    var flash: FlashMode { didSet { defaults.set(flash.rawValue, forKey: "flash") } }
    var timer: SelfTimer { didSet { defaults.set(timer.rawValue, forKey: "timer") } }
    var stampOn: Bool { didSet { defaults.set(stampOn, forKey: "stampOn") } }
    var stampYear: Int { didSet { defaults.set(stampYear, forKey: "stampYear") } }
    /// Every photo gets a second one, a moment after the pose.
    var oneAfter: Bool { didSet { defaults.set(oneAfter, forKey: "isOneAfter") } }
    var keepPlainCopy: Bool { didSet { defaults.set(keepPlainCopy, forKey: "keepPlainCopy") } }
    var sounds: Bool { didSet { defaults.set(sounds, forKey: "sounds") } }
    private(set) var picturesTaken: Int { didSet { defaults.set(picturesTaken, forKey: "picturesTaken") } }
    /// True once the price page was open with a price on it, whichever way the person got there.
    var hasSeenPrices: Bool { didSet { defaults.set(hasSeenPrices, forKey: "hasSeenPrices") } }
    var hasStarted: Bool { didSet { defaults.set(hasStarted, forKey: "hasStarted") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        look = CameraLook.ID(rawValue: defaults.string(forKey: "look") ?? "") ?? .pocket
        flash = FlashMode(rawValue: defaults.string(forKey: "flash") ?? "") ?? .auto
        timer = SelfTimer(rawValue: defaults.integer(forKey: "timer")) ?? .off
        stampOn = defaults.object(forKey: "stampOn") as? Bool ?? true
        stampYear = defaults.object(forKey: "stampYear") as? Int ?? DateStamp.defaultYear
        oneAfter = defaults.object(forKey: "oneAfter") as? Bool ?? true
        keepPlainCopy = defaults.bool(forKey: "keepPlainCopy")
        sounds = defaults.object(forKey: "sounds") as? Bool ?? true
        picturesTaken = defaults.integer(forKey: "picturesTaken")
        hasSeenPrices = defaults.bool(forKey: "hasSeenPrices")
        hasStarted = defaults.bool(forKey: "hasStarted")
    }

    /// Counts a finished picture. True on the few that are a good moment for Apple's own rating question:
    /// late enough that the person knows the app, and rare enough not to nag.
    func countPicture() -> Bool {
        picturesTaken += 1
        return Self.isRatingMoment(picturesTaken)
    }

    static func isRatingMoment(_ pictures: Int) -> Bool { [10, 60, 200].contains(pictures) }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// Today's stamp, or nil when the stamp is switched off.
    var stampText: String? { stampOn ? DateStamp.text(for: .now, year: stampYear, calendar: Self.calendar) : nil }
}
