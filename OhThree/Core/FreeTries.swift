import Foundation

/// Counts the free tries on each paid camera. A try is one photo or one video.
/// The three free cameras are never counted. Kept on the phone, so there is no server and no account.
struct FreeTries {
    static let perCamera = 3

    enum Access: Equatable {
        case unlimited
        case tries(left: Int)
        var isAllowed: Bool { self != .tries(left: 0) }
    }

    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ id: CameraLook.ID) -> String { "tries.\(id.rawValue)" }

    func access(to look: CameraLook, paid: Bool) -> Access {
        if paid || look.isFree { return .unlimited }
        return .tries(left: max(0, Self.perCamera - defaults.integer(forKey: key(look.id))))
    }

    /// Call only after the photo or video exists, so a failed one never costs a try.
    func use(_ look: CameraLook, paid: Bool) {
        guard !paid, !look.isFree else { return }
        defaults.set(min(Self.perCamera, defaults.integer(forKey: key(look.id)) + 1), forKey: key(look.id))
    }
}
