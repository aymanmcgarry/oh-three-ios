import Photos

/// Adds finished pictures to the Photos app. The app only asks to add, so it can never look at anything there.
enum PhotoLibrary {
    enum Outcome { case saved, refused, failed }

    static var hasNotAsked: Bool { PHPhotoLibrary.authorizationStatus(for: .addOnly) == .notDetermined }

    static func add(photo data: Data) async -> Outcome {
        await add { PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil) }
    }

    static func add(videoAt url: URL) async -> Outcome {
        await add { PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil) }
    }

    private static func add(_ change: @escaping () -> Void) async -> Outcome {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .refused }
        do {
            try await PHPhotoLibrary.shared().performChanges(change)
            return .saved
        } catch { return .failed }
    }
}
