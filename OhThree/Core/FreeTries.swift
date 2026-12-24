import Foundation

/// Counts the free photos on each paid camera and the free video clips.
/// Kept on the phone, so there is no server and no account.
struct FreeTries {
    static let photosPerCamera = 3
    static let videoClips = 3
    static let clipSeconds = 15.0

    enum Access: Equatable {
        case unlimited
        case tries(left: Int)
        var isAllowed: Bool { self != .tries(left: 0) }
    }

    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func photoKey(_ id: CameraLook.ID) -> String { "tries.photo.\(id.rawValue)" }
    private let clipKey = "tries.video"

    func photos(with look: CameraLook, paid: Bool) -> Access {
        if paid || look.isFree { return .unlimited }
        return .tries(left: max(0, Self.photosPerCamera - defaults.integer(forKey: photoKey(look.id))))
    }

    func videos(paid: Bool) -> Access {
        if paid { return .unlimited }
        return .tries(left: max(0, Self.videoClips - defaults.integer(forKey: clipKey)))
    }

    /// Call only after the photo exists, so a failed photo never costs a try.
    func usePhoto(with look: CameraLook, paid: Bool) {
        guard !paid, !look.isFree else { return }
        defaults.set(min(Self.photosPerCamera, defaults.integer(forKey: photoKey(look.id)) + 1), forKey: photoKey(look.id))
    }

    func useVideo(paid: Bool) {
        guard !paid else { return }
        defaults.set(min(Self.videoClips, defaults.integer(forKey: clipKey) + 1), forKey: clipKey)
    }
}
