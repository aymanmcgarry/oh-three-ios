import Foundation
import Observation

enum FlashMode: String, CaseIterable {
    case auto, on, off
    var label: String {
        switch self { case .auto: "Auto"; case .on: "On"; case .off: "Off" }
    }
    var next: FlashMode {
        switch self { case .auto: .on; case .on: .off; case .off: .auto }
    }
}

enum SelfTimer: Int, CaseIterable {
    case off = 0, three = 3, ten = 10
    var label: String { self == .off ? "Off" : "\(rawValue) seconds" }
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
    var keepPlainCopy: Bool { didSet { defaults.set(keepPlainCopy, forKey: "keepPlainCopy") } }
    var sounds: Bool { didSet { defaults.set(sounds, forKey: "sounds") } }
    var hasStarted: Bool { didSet { defaults.set(hasStarted, forKey: "hasStarted") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        look = CameraLook.ID(rawValue: defaults.string(forKey: "look") ?? "") ?? .pocket
        flash = FlashMode(rawValue: defaults.string(forKey: "flash") ?? "") ?? .auto
        timer = SelfTimer(rawValue: defaults.integer(forKey: "timer")) ?? .off
        stampOn = defaults.object(forKey: "stampOn") as? Bool ?? true
        stampYear = defaults.object(forKey: "stampYear") as? Int ?? DateStamp.defaultYear
        keepPlainCopy = defaults.bool(forKey: "keepPlainCopy")
        sounds = defaults.object(forKey: "sounds") as? Bool ?? true
        hasStarted = defaults.bool(forKey: "hasStarted")
    }

    /// Today's stamp, or nil when the stamp is switched off.
    var stampText: String? { stampOn ? DateStamp.text(for: .now, year: stampYear) : nil }
}
