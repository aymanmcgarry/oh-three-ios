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
        /// "That was free try 3 of 3", when a try was used.
        let note: String?
        var saving: Saving
        var id: String { item.id }
    }

    enum PayReason: Identifiable, Equatable {
        case triesUsed(CameraLook.ID), asked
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
    private var isRatingMoment = false
    /// Goes up when a try is used, so the counters on screen refresh.
    private var triesVersion = 0
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var clipLook: CameraLook = CameraLook.all[0]

    /// A camera that isn't out yet, for example after the phone's date was moved back, falls back to the first one.
    var look: CameraLook {
        let wanted = CameraLook.look(prefs.look)
        return calendar.isOut(wanted) ? wanted : CameraLook.look(.pocket)
    }

    /// Which cameras are out today.
    var calendar: CameraCalendar { CameraCalendar(today: today) }
    private var today = AppModel.now

    init() {
        var defaults = UserDefaults.standard
        var folder: URL?
        #if DEBUG
        let wanted = ProcessInfo.processInfo.arguments
        if wanted.contains("-freshStart") || wanted.contains("-sameAsBefore") {
            defaults = UserDefaults(suiteName: "tests")!
            let place = FileManager.default.temporaryDirectory.appending(path: "tests")
            if wanted.contains("-freshStart") {
                defaults.removePersistentDomain(forName: "tests")
                try? FileManager.default.removeItem(at: place)
            }
            folder = place
        }
        #endif
        prefs = Preferences(defaults: defaults)
        tries = FreeTries(defaults: defaults)
        album = Album(folder: folder)
        camera.use(look)
        camera.onClipEnd = { [weak self] result in Task { @MainActor in self?.clipEnded(result) } }
    }

    /// The real date. Tests can ask for another one.
    private static var now: Date {
        #if DEBUG
        let words = ProcessInfo.processInfo.arguments
        if let place = words.firstIndex(of: "-today"), words.count > place + 1 {
            return ISO8601DateFormatter().date(from: words[place + 1] + "T12:00:00Z") ?? .now
        }
        #endif
        return .now
    }

    // MARK: Starting

    /// Asks for the camera while the welcome screen is still showing.
    func startShooting() async {
        await camera.start()
        prefs.hasStarted = true
    }

    func becameActive() {
        today = Self.now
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

    func access(to look: CameraLook) -> FreeTries.Access {
        _ = triesVersion
        return tries.access(to: look, paid: purchases.isPaid)
    }

    /// The small line under the camera's name.
    func status(for look: CameraLook) -> String {
        if camera.isRecording { return String(localized: "Recording") }
        switch access(to: look) {
        case .unlimited: return look.isFree ? String(localized: "Free") : isNew(look) ? String(localized: "New this month") : String(localized: "In your plan")
        case .tries(let left): return isNew(look) ? String(localized: "New. \(Self.triesLeft(left))") : Self.triesLeft(left)
        }
    }

    private func isNew(_ look: CameraLook) -> Bool { calendar.newThisMonth == look }

    nonisolated static func triesLeft(_ left: Int) -> String {
        left == 0 ? String(localized: "No free tries left") : left == 1 ? String(localized: "1 free try left") : String(localized: "\(left) free tries left")
    }

    // MARK: The button

    func pressButton() {
        if camera.isRecording { camera.endClip(); return }
        if countdownTask != nil { cancelCountdown(); return }
        guard !isTaking else { return }
        countdownTask = Task {
            defer { countdownTask = nil }
            await purchases.refreshIfNeeded()
            guard access(to: look).isAllowed else {
                payReason = .triesUsed(look.id)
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
            finish(try album.add(photo: data), look: look, note: useTry(look))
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

    private func useTry(_ look: CameraLook) -> String? {
        tries.use(look, paid: purchases.isPaid)
        triesVersion += 1
        guard case .tries(let left) = access(to: look) else { return nil }
        return String(localized: "That was free try \(FreeTries.perCamera - left) of \(FreeTries.perCamera).")
    }

    // MARK: Clips

    private func startClip() async {
        guard !CameraController.isNearlyFull else { problem = Self.fullPhone; return }
        clipLook = look
        let sound = await CameraController.allowed(.audio)
        guard camera.state == .running else { return }
        camera.startClip(stamp: prefs.stampText, withSound: sound)
    }

    private func clipEnded(_ result: Result<URL, Error>) {
        do {
            let item = try album.add(videoAt: result.get())
            finish(item, look: clipLook, note: useTry(clipLook))
            Task { settle(await PhotoLibrary.add(videoAt: item.url), for: item.id) }
        } catch { problem = CameraController.CameraError.clipFailed.errorDescription }
    }

    // MARK: Old photos

    /// Saves a copy of an old photo with a look on it. Returns false when it needs paying for or failed.
    func saveCopy(of picture: CIImage, look: CameraLook) async -> Bool {
        await purchases.refreshIfNeeded()
        guard access(to: look).isAllowed else { return false }
        let data = await Task.detached(priority: .userInitiated) {
            LookRenderer.shared.photo(from: picture, look: look, stamp: nil)
        }.value
        do {
            guard let data else { throw CameraController.CameraError.noPicture }
            finish(try album.add(photo: data), look: look, note: useTry(look))
            Task { await saveToPhotos(data, plain: nil) }
            return true
        } catch {
            problem = Self.words(for: error)
            return false
        }
    }

    // MARK: After the picture

    private func finish(_ item: Album.Item, look: CameraLook, note: String?) {
        isRatingMoment = prefs.countPicture()
        finished = Finished(item: item, look: look, note: note, saving: .working)
    }

    /// True once for a picture that is a good moment to ask for a rating. Never while tests are running.
    func takeRatingMoment() -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0 == "-freshStart" || $0 == "-sameAsBefore" }) { return false }
        #endif
        defer { isRatingMoment = false }
        return isRatingMoment
    }

    private func settle(_ outcome: PhotoLibrary.Outcome, for id: String?) {
        guard finished?.id == id else { return }
        finished?.saving = outcome == .saved ? .saved : .albumOnly
    }

    func delete(_ item: Album.Item) {
        do {
            try album.delete(item)
            if finished?.item == item { finished = nil }
        } catch { problem = String(localized: "That couldn’t be deleted. Try again.") }
    }

    /// "Keep my 3 free cameras": straight back to shooting with something that works.
    func keepFreeCameras() {
        if payReason != .asked { choose(.pocket) }
        payReason = nil
    }

    private static let fullPhone = String(localized: "Your iPhone is almost full. Free up some space and try again.")

    private static func words(for error: Error) -> String {
        if (error as NSError).code == NSFileWriteOutOfSpaceError { return fullPhone }
        return (error as? CameraController.CameraError)?.errorDescription ?? String(localized: "That didn’t work. Try again. It did not use a free try.")
    }
}
