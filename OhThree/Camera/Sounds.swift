import AudioToolbox
import Foundation

/// The countdown beep. The shutter sound itself is the iPhone's own.
enum Sounds {
    private static let beep: SystemSoundID = {
        var id: SystemSoundID = 0
        if let url = Bundle.main.url(forResource: "beep", withExtension: "wav") { AudioServicesCreateSystemSoundID(url as CFURL, &id) }
        return id
    }()

    static func playBeep() { AudioServicesPlaySystemSound(beep) }
}
