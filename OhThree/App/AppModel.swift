import CoreImage
import Observation
import SwiftUI

/// What the app is doing right now. Screens read it and call its methods; they hold no rules of their own.
@MainActor
@Observable
final class AppModel {
    enum Mode { case photo, video }

    struct Finished: Identifiable, Equatable {
        enum Saving: Equatable { case working, saved, albumOnly }
        let item: Album.Item
        let look: CameraLook
        /// "That was free photo 3 of 3", when a try was used.
        let note: String?
        var saving: Saving
        var id: String { item.id }
    }

    enum PayReason: Identifiable, Equatable {
        case photosUsed(CameraLook.ID), clipsUsed, asked
        var id: String { "\(self)" }
    }

    let prefs: Preferences
    let album: Album
    let camera = CameraController()
    let purchases = Purchases()
    private let tries: FreeTries

    var mode: Mode = .photo
    var finished: Finished?
    var payReason: PayReason?
    var problem: String?
    private(set) var countdown: Int?
    private(set) var isTaking = false
    /// Goes up when a try is used, so the counters on screen refresh.
    private var triesVersion = 0
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var clipLook: CameraLook = CameraLook.all[0]

    var look: CameraLook { CameraLook.look(prefs.look) }

    init() {
        var defaults = UserDefaults.standard
        var folder: URL?
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-freshStart") {
            defaults = UserDefaults(suiteName: "fresh")!
            defaults.removePersistentDomain(forName: "fresh")
            folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        }
        #endif
        prefs = Preferences(defaults: defaults)
        tries = FreeTries(defaults: defaults)
        album = Album(folder: folder)
        camera.use(CameraLook.look(prefs.look))
        camera.onClipEnd = { [weak self] result in Task { @MainActor in self?.clipEnded(result) } }
    }

    // MARK: Starting

    /// Asks for the camera while the welcome screen is still showing.
    func startShooting() async {
        await camera.start()
        prefs.hasStarted = true
    }

    func becameActive() {
        Task { await purchases.refresh() }
        guard prefs.hasStarted else { return }
        Task { await camera.start() }
    }

    // MARK: Choosing

    func choose(_ id: CameraLook.ID) {
        guard !camera.isRecording else { return }
        prefs.look = id
        camera.use(CameraLook.look(id))
    }

    func photoAccess(_ look: CameraLook) -> FreeTries.Access {
        _ = triesVersion
        return tries.photos(with: look, paid: purchases.isPaid)
    }

    var clipAccess: FreeTries.Access {
        _ = triesVersion
        return tries.videos(paid: purchases.isPaid)
    }

    /// The small line under the camera's name.
    func status(for look: CameraLook) -> String {
        if camera.isRecording { return "Recording, up to 0:15" }
        if mode == .video {
            switch clipAccess {
            case .unlimited: return "Yours"
            case .tries(let left): return Self.count(left, "free clip")
            }
        }
        switch photoAccess(look) {
        case .unlimited: return purchases.isPaid ? "Yours" : "Free"
        case .tries(let left): return Self.count(left, "free photo")
        }
    }

    nonisolated static func count(_ left: Int, _ thing: String) -> String {
        left == 0 ? "No \(thing)s left" : "\(left) \(thing)\(left == 1 ? "" : "s") left"
    }

    // MARK: The button

    func pressButton() {
        if camera.isRecording { camera.endClip(); return }
        if countdownTask != nil { cancelCountdown(); return }
        guard !isTaking else { return }
        countdownTask = Task {
            defer { countdownTask = nil }
            if purchases.isChecking { await purchases.refresh() }
            guard mode == .photo ? photoAccess(look).isAllowed : clipAccess.isAllowed else {
                payReason = mode == .photo ? .photosUsed(look.id) : .clipsUsed
                return
            }
            guard await count(from: prefs.timer.rawValue) else { return }
            if mode == .photo { await takePhoto() } else { await startClip() }
        }
    }

    private func count(from seconds: Int) async -> Bool {
        guard seconds > 0 else { return true }
        for left in stride(from: seconds, to: 0, by: -1) {
            countdown = left
            if prefs.sounds { Sounds.playBeep() }
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { countdown = nil; return false }
        }
        countdown = nil
        return true
    }

    func cancelCountdown() {
        guard countdown != nil else { return }
        countdownTask?.cancel()
        countdown = nil
    }

    private func takePhoto() async {
        isTaking = true
        defer { isTaking = false }
        let look = look, stamp = prefs.stampText, plainWanted = prefs.keepPlainCopy
        do {
            let plain = try await camera.takePhoto(flash: prefs.flash, silent: !prefs.sounds)
            let data = await Task.detached(priority: .userInitiated) {
                LookRenderer.shared.photo(from: plain, look: look, stamp: stamp)
            }.value
            guard let data else { throw CameraController.CameraError.noPicture }
            finish(try album.add(photo: data), look: look, note: usePhoto(look))
            // The person can already be taking the next photo while this one is saved.
            Task { await saveToPhotos(data, plain: plainWanted ? plain : nil) }
        } catch { problem = Self.words(for: error) }
    }

    private func saveToPhotos(_ data: Data, plain: CIImage?) async {
        let id = finished?.id
        let outcome = await PhotoLibrary.add(photo: data)
        settle(outcome, for: id)
        guard let plain, outcome == .saved else { return }
        let copy = await Task.detached {
            LookRenderer.shared.context.jpegRepresentation(of: plain, colorSpace: LookRenderer.colorSpace)
        }.value
        if let copy { _ = await PhotoLibrary.add(photo: copy) }
    }

    private func usePhoto(_ look: CameraLook) -> String? {
        tries.usePhoto(with: look, paid: purchases.isPaid)
        triesVersion += 1
        guard case .tries(let left) = photoAccess(look) else { return nil }
        return "That was free photo \(FreeTries.photosPerCamera - left) of \(FreeTries.photosPerCamera)."
    }

    // MARK: Clips

    private func startClip() async {
        clipLook = look
        let sound = await CameraController.allowed(.audio)
        guard camera.state == .running else { return }
        camera.startClip(stamp: prefs.stampText, withSound: sound)
    }

    private func clipEnded(_ result: Result<URL, Error>) {
        do {
            let item = try album.add(videoAt: result.get())
            tries.useVideo(paid: purchases.isPaid)
            triesVersion += 1
            var note: String?
            if case .tries(let left) = clipAccess { note = "That was free clip \(FreeTries.videoClips - left) of \(FreeTries.videoClips)." }
            finish(item, look: clipLook, note: note)
            Task { settle(await PhotoLibrary.add(videoAt: item.url), for: item.id) }
        } catch { problem = CameraController.CameraError.clipFailed.errorDescription }
    }

    // MARK: Old photos

    /// Saves a copy of an old photo with a look on it. Returns false when it needs paying for or failed.
    func saveCopy(of picture: CIImage, look: CameraLook) async -> Bool {
        if purchases.isChecking { await purchases.refresh() }
        guard photoAccess(look).isAllowed else { return false }
        let data = await Task.detached(priority: .userInitiated) {
            LookRenderer.shared.photo(from: picture, look: look, stamp: nil)
        }.value
        do {
            guard let data else { throw CameraController.CameraError.noPicture }
            finish(try album.add(photo: data), look: look, note: usePhoto(look))
            Task { await saveToPhotos(data, plain: nil) }
            return true
        } catch {
            problem = Self.words(for: error)
            return false
        }
    }

    // MARK: After the picture

    private func finish(_ item: Album.Item, look: CameraLook, note: String?) {
        finished = Finished(item: item, look: look, note: note, saving: .working)
    }

    private func settle(_ outcome: PhotoLibrary.Outcome, for id: String?) {
        guard finished?.id == id else { return }
        finished?.saving = outcome == .saved ? .saved : .albumOnly
    }

    func delete(_ item: Album.Item) {
        do {
            try album.delete(item)
            if finished?.item == item { finished = nil }
        } catch { problem = "That couldn’t be deleted. Try again." }
    }

    /// "Keep my 3 free cameras": straight back to shooting with something that works.
    func keepFreeCameras() {
        if payReason != .asked {
            if case .photosUsed = payReason { choose(.pocket) }
            mode = .photo
        }
        payReason = nil
    }

    private static func words(for error: Error) -> String {
        if (error as NSError).code == NSFileWriteOutOfSpaceError { return "Your iPhone is full. Free up some space and try again." }
        return (error as? CameraController.CameraError)?.errorDescription ?? "That didn’t work. Try again. It did not use a free try."
    }
}
