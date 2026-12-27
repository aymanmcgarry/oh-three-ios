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
        let id: String
        var item: Album.Item
        /// The second picture, taken a moment after the pose.
        var after: Album.Item?
        let look: CameraLook
        /// "That was free try 3 of 3", when a try was used.
        let note: String?
        var saving: Saving
        var items: [Album.Item] { [item] + (after.map { [$0] } ?? []) }
    }

    enum PayReason: Identifiable, Equatable {
        case triesUsed(CameraLook.ID), asked
        /// Comes up by itself, once ever, after the first finished picture.
        case firstPicture
        var id: String { "\(self)" }
    }

    /// Shown just before iPhone asks its own question, so the question never comes out of nowhere.
    enum HeadsUp { case photos, sound }

    let prefs: Preferences
    let album: Album
    let camera = CameraController()
    let purchases: Purchases
    private let tries: FreeTries

    var mode: Mode = .photo
    var finished: Finished?
    var payReason: PayReason?
    var problem: String?
    private(set) var headsUp: HeadsUp?
    @ObservationIgnored private var afterHeadsUp: [CheckedContinuation<Void, Never>] = []
    private(set) var countdown: Int?
    private(set) var isTaking = false
    /// Between the pose and the picture after it.
    private(set) var isOneMoreComing = false
    /// The second picture is being taken. The words stay until it is, so nobody lowers the phone too early.
    private(set) var isTakingOneAfter = false
    /// How long the second picture waits, so people have time to relax.
    private static let pause: Duration = {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-longPause") { return .seconds(6) }
        #endif
        return .seconds(1.2)
    }()
    private var isRatingMoment = false
    /// Goes up when a try is used, so the counters on screen refresh.
    private var triesVersion = 0
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var clipLook: CameraLook = CameraLook.all[0]

    var look: CameraLook { CameraLook.look(prefs.look) }

    /// Tests bring their own place for choices and pictures, and their own shop.
    init(defaults ownDefaults: UserDefaults? = nil, folder ownFolder: URL? = nil, purchases ownShop: Purchases? = nil) {
        purchases = ownShop ?? Purchases()
        var defaults = ownDefaults ?? .standard
        var folder = ownFolder
        #if DEBUG
        let wanted = ProcessInfo.processInfo.arguments
        if wanted.contains("-freshStart") || wanted.contains("-sameAsBefore") {
            defaults = UserDefaults(suiteName: "tests")!
            let place = FileManager.default.temporaryDirectory.appending(path: "tests")
            if wanted.contains("-freshStart") {
                defaults.removePersistentDomain(forName: "tests")
                try? FileManager.default.removeItem(at: place)
                try? FileManager.default.removeItem(at: Album.unfinished)
            }
            folder = place
            // Summer 01 with no tries left, without taking three pictures first.
            if wanted.contains("-summerIsUsedUp") { for _ in 0..<FreeTries.perCamera { FreeTries(defaults: defaults).use(CameraLook.look(.beach), paid: false) } }
        }
        #endif
        SavedData.update(defaults)
        prefs = Preferences(defaults: defaults)
        #if DEBUG
        if wanted.contains("-pricesWereSeen") { prefs.hasSeenPrices = true }
        #endif
        tries = FreeTries(defaults: defaults)
        album = Album(folder: folder)
        camera.use(look, year: prefs.stampYear)
        // A video that was cut off when the app stopped goes into the album.
        Task { [album] in await album.rescueClips() }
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

    /// Returns when the person has pressed Continue. Returns at once when iPhone has already asked.
    private func explain(_ next: HeadsUp) async {
        let isNew = switch next {
        case .photos: PhotoLibrary.hasNotAsked
        case .sound: CameraController.hasNotAsked(.audio)
        }
        guard isNew else { return }
        headsUp = next
        await withCheckedContinuation { afterHeadsUp.append($0) }
    }

    func continueAfterHeadsUp() {
        headsUp = nil
        let waiting = afterHeadsUp
        afterHeadsUp = []
        waiting.forEach { $0.resume() }
    }

    // MARK: Choosing

    func choose(_ id: CameraLook.ID) {
        guard !camera.isRecording else { return }
        prefs.look = id
        camera.use(CameraLook.look(id), year: prefs.stampYear)
    }

    func chooseYear(_ year: Int) {
        guard !camera.isRecording else { return }
        prefs.stampYear = year
        camera.use(look, year: year)
    }

    func access(to look: CameraLook) -> FreeTries.Access {
        _ = triesVersion
        return tries.access(to: look, paid: purchases.isPaid)
    }

    /// The small line under the camera's name.
    func status(for look: CameraLook) -> String {
        if camera.isRecording { return String(localized: "Recording") }
        switch access(to: look) {
        case .unlimited: return look.isFree ? String(localized: "Free") : isNew(look) ? String(localized: "New, in your plan") : String(localized: "In your plan")
        case .tries(let left): return isNew(look) ? String(localized: "New. \(Self.triesLeft(left))") : Self.triesLeft(left)
        }
    }

    private func isNew(_ look: CameraLook) -> Bool { look == .newest }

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
            // A free camera never waits for the App Store.
            if !look.isFree { await purchases.refreshIfNeeded() }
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
        let start = ContinuousClock.now
        for left in stride(from: seconds, to: 0, by: -1) {
            countdown = left
            if prefs.sounds { Sounds.playBeep() }
            // Follows the clock, so a slow phone doesn't stretch the wait.
            try? await Task.sleep(until: start + .seconds(seconds - left + 1), clock: .continuous)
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
        let look = look, isPair = prefs.oneAfter
        do {
            let plain = try await camera.takePhoto(isPair ? .pose : .only, flash: prefs.flash, silent: !prefs.sounds)
            // The light glows while the first picture is being made. That one is safe in the album before the second is taken.
            let second = isPair ? Task { try await takeOneAfter() } : nil
            let first: Made
            let note: String?
            do {
                first = try await make(from: plain, look: look)
                note = useTry(look)
            } catch {
                second?.cancel()
                _ = await second?.result
                throw error
            }
            var made = [first]
            // Without the second picture there is still the first, so that is no reason to complain.
            if let after = try? await second?.value, let extra = try? await make(from: after, look: look) { made.append(extra) }
            finish(first.item, after: made.count > 1 ? made[1].item : nil, look: look, note: note)
            // The person can already be taking the next photo while these are saved.
            Task { await saveToPhotos(made) }
        } catch { problem = Self.words(for: error) }
    }

    /// A finished photo, already in the album.
    private struct Made {
        let item: Album.Item
        let data: Data
        /// Only when the person wants the plain copy too.
        let plain: CIImage?
    }

    private func make(from plain: CIImage, look: CameraLook) async throws -> Made {
        let stamp = prefs.stampText, year = prefs.stampYear
        let data = await Task.detached(priority: .userInitiated) {
            LookRenderer.shared.photo(from: plain, look: look, year: year, stamp: stamp)
        }.value
        guard let data else { throw CameraController.CameraError.noPicture }
        return Made(item: try album.add(photo: data), data: data, plain: prefs.keepPlainCopy ? plain : nil)
    }

    /// Says that one more is coming, waits, and takes it.
    private func takeOneAfter() async throws -> CIImage {
        isOneMoreComing = true
        camera.glow(true)
        defer { isOneMoreComing = false; isTakingOneAfter = false; camera.glow(false) }
        try await Task.sleep(for: Self.pause / 2)
        // Off again well before the picture, so the light in it is right.
        camera.glow(false)
        try await Task.sleep(for: Self.pause / 2)
        isTakingOneAfter = true
        return try await camera.takePhoto(.oneAfter, flash: prefs.flash, silent: !prefs.sounds)
    }

    private func saveToPhotos(_ made: [Made]) async {
        let id = finished?.id
        await explain(.photos)
        var isSaved = true
        for one in made {
            let outcome = await PhotoLibrary.add(photo: one.data)
            if outcome != .saved { isSaved = false }
        }
        settle(isSaved ? .saved : .failed, for: id)
        guard isSaved else { return }
        for plain in made.compactMap(\.plain) {
            let copy = await Task.detached {
                LookRenderer.shared.context.jpegRepresentation(of: plain, colorSpace: LookRenderer.colorSpace)
            }.value
            if let copy { _ = await PhotoLibrary.add(photo: copy) }
        }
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
        await explain(.sound)
        let sound = await CameraController.allowed(.audio)
        guard camera.state == .running else { return }
        camera.startClip(stamp: prefs.stampText, withSound: sound)
    }

    private func clipEnded(_ result: Result<URL, Error>) {
        do {
            let item = try album.add(videoAt: result.get())
            finish(item, look: clipLook, note: useTry(clipLook))
            Task {
                await explain(.photos)
                settle(await PhotoLibrary.add(videoAt: item.url), for: item.id)
            }
        } catch { problem = CameraController.CameraError.clipFailed.errorDescription }
    }

    // MARK: Old photos

    enum Copy { case saved, needsPlan, failed }

    /// Saves a copy of an old photo with a look on it. The camera picked for it counts, not the one on the main screen.
    func saveCopy(of picture: CIImage, look: CameraLook) async -> Copy {
        if !look.isFree { await purchases.refreshIfNeeded() }
        guard access(to: look).isAllowed else { return .needsPlan }
        let year = prefs.stampYear
        let data = await Task.detached(priority: .userInitiated) {
            LookRenderer.shared.photo(from: picture, look: look, year: year, stamp: nil)
        }.value
        do {
            guard let data else { throw CameraController.CameraError.noPicture }
            let copy = Made(item: try album.add(photo: data), data: data, plain: nil)
            finish(copy.item, look: look, note: useTry(look))
            Task { await saveToPhotos([copy]) }
            return .saved
        } catch {
            problem = Self.words(for: error)
            return .failed
        }
    }

    // MARK: After the picture

    private func finish(_ item: Album.Item, after: Album.Item? = nil, look: CameraLook, note: String?) {
        isRatingMoment = prefs.countPicture()
        finished = Finished(id: item.id, item: item, after: after, look: look, note: note, saving: .working)
        trace("finished \(item.id)")
    }

    /// "Next photo": back to the camera. After the first finished picture the price page comes up on the way, once ever.
    /// Closing it returns to the picture, so nothing is lost and the next press goes on to the camera.
    func leaveResult() {
        trace("next: finished \(finished?.id ?? "none"), prices now \(showsPricesNow), pay \(payReason?.id ?? "none")")
        // A press while the price page is already asked for means that it never came up. Then this button still leads to the camera.
        guard showsPricesNow, payReason == nil else { finished = nil; payReason = nil; return }
        payReason = .firstPicture
    }

    /// Never while a picture is still being saved, because iPhone may be asking about Photos right then,
    /// and never for a picture that brings up Apple's rating question.
    private var showsPricesNow: Bool {
        guard let finished, finished.saving != .working, !prefs.hasSeenPrices, !Preferences.isRatingMoment(prefs.picturesTaken) else { return false }
        return !purchases.isPaid && !purchases.isChecking && purchases.shelf == .ready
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

    func delete(_ items: [Album.Item]) {
        do {
            for item in items {
                try album.delete(item)
                guard let shown = finished, shown.items.contains(item) else { continue }
                // The other one of a pair stays on screen.
                if let left = shown.items.first(where: { $0 != item }) {
                    finished?.item = left
                    finished?.after = nil
                } else { finished = nil }
            }
        } catch { problem = String(localized: "That couldn’t be deleted. Try again.") }
    }

    func deleteAll() {
        do {
            finished = nil
            try album.deleteAll()
        } catch { problem = String(localized: "That couldn’t be deleted. Try again.") }
    }

    /// "Keep my 3 free cameras" goes straight back to shooting with something that works. "Not now" changes nothing.
    func keepFreeCameras() {
        if case .triesUsed = payReason { choose(.pocket) }
        payReason = nil
    }

    private static let fullPhone = String(localized: "Your iPhone is almost full. Free up some space and try again.")

    private static func words(for error: Error) -> String {
        if (error as NSError).code == NSFileWriteOutOfSpaceError { return fullPhone }
        return (error as? CameraController.CameraError)?.errorDescription ?? String(localized: "That didn’t work. Try again. It did not use a free try.")
    }
}
