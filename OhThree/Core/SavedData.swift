import Foundation

/// The version number of what the app keeps on the phone: choices, free tries and the album.
/// Raise `current` and add a step when a new app version keeps something differently.
enum SavedData {
    static let current = 1
    private static let key = "savedDataVersion"

    /// Brings data from an older app version up to date, one step at a time. Call before anything reads it.
    static func update(_ defaults: UserDefaults) {
        var version = defaults.integer(forKey: key)
        // Data from a newer app stays as it is.
        guard version < current else { return }
        while version < current {
            switch version {
            case 0: break // A first install. There is nothing to change yet.
            default: break
            }
            version += 1
        }
        defaults.set(current, forKey: key)
    }

    static func version(_ defaults: UserDefaults) -> Int { defaults.integer(forKey: key) }
}
