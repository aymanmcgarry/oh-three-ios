import CoreImage
import Observation
import StoreKit
import XCTest
@testable import OhThree

/// What ModelTests can't do on an iPhone without a real camera: clips, faults, and what ends up in Photos.
@MainActor
final class ModelOnLinuxTests: XCTestCase {
    private var defaults: UserDefaults!
    private var folder: URL!
    private var store: PretendStore { .now }

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "linux")
        defaults.removePersistentDomain(forName: "linux")
        folder = FileManager.default.temporaryDirectory.appending(path: "linux-\(UUID().uuidString)")
        PretendStore.now = PretendStore()
        PhotoLibrary.hasNotAsked = false; PhotoLibrary.answer = .saved; PhotoLibrary.added = []
        LookRenderer.fails = false
        CameraController.isNearlyFull = false; CameraController.hasNotAskedForSound = false; CameraController.allowsSound = true
        Sounds.beeps = 0
        try? FileManager.default.removeItem(at: Album.unfinished)
    }

    private func open() async -> AppModel {
        let model = AppModel(defaults: defaults, folder: folder)
        await model.startShooting()
        model.prefs.oneAfter = false
        return model
    }

    private func soon(_ what: String, _ isTrue: () -> Bool) async {
        for _ in 0..<500 where !isTrue() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isTrue(), what)
    }

    private func press(_ model: AppModel) async {
        model.finished = nil; model.payReason = nil; model.problem = nil
        model.pressButton()
        await soon("the button did something") { model.finished != nil || model.payReason != nil || model.problem != nil }
        try? await Task.sleep(for: .milliseconds(50))
    }

    private func pay(until end: Date = .now + 1000) {
        store.owned = [.verified(.init(ends: end))]
    }

    private var today: String { DateStamp.text(for: .now, year: 2005) }

    // MARK: Photos

    func testThePictureGetsItsCameraYearAndDate() async throws {
        let model = await open()
        XCTAssertEqual(model.camera.using, "pocket 2003")
        model.choose(.silver)
        XCTAssertEqual(model.camera.using, "silver 2003")
        model.chooseYear(2005)
        XCTAssertEqual(model.camera.using, "silver 2005")
        model.prefs.flash = .on
        await press(model)
        XCTAssertEqual(model.camera.asked, ["only on"])
        let words = "only | silver | 2005 | \(today)"
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(model.finished?.item.url), encoding: .utf8), words)
        XCTAssertEqual(model.finished?.look.id, .silver)
        await soon("saved") { model.finished?.saving == .saved }
        XCTAssertEqual(PhotoLibrary.added, [words])
        model.prefs.stampOn = false
        model.prefs.sounds = false
        await press(model)
        XCTAssertEqual(model.camera.asked.last, "only on silent")
        await soon("saved") { model.finished?.saving == .saved }
        XCTAssertEqual(PhotoLibrary.added.last, "only | silver | 2005 | no date")
        let again = AppModel(defaults: defaults, folder: folder)
        XCTAssertEqual(again.camera.using, "silver 2005")
    }

    func testAPairGoesToPhotosWithPlainCopies() async {
        let model = await open()
        model.prefs.oneAfter = true
        model.prefs.keepPlainCopy = true
        model.chooseYear(2005)
        model.pressButton()
        await soon("one more is coming") { model.isOneMoreComing }
        XCTAssertTrue(model.isTaking)
        await soon("finished") { model.finished != nil }
        XCTAssertFalse(model.isOneMoreComing)
        XCTAssertFalse(model.isTakingOneAfter)
        await soon("ready") { !model.isTaking }
        XCTAssertEqual(model.camera.asked, ["pose auto", "glow", "dark", "oneAfter auto", "dark"])
        await soon("saved") { PhotoLibrary.added.count == 4 }
        XCTAssertEqual(PhotoLibrary.added, ["pose | pocket | 2005 | \(today)", "oneAfter | pocket | 2005 | \(today)", "plain pose", "plain oneAfter"])
    }

    /// The light glows for half of the wait and is off again well before the second picture. The words stay until that one is being taken.
    func testTheWaitBeforeTheOneAfter() async {
        let model = await open()
        XCTAssertFalse(model.isTakingOneAfter)
        XCTAssertFalse(model.takeRatingMoment())
        model.prefs.oneAfter = true
        var seen: [String] = []
        model.camera.whileTaking = { seen.append("\($0) \(model.isOneMoreComing) \(model.isTakingOneAfter)") }
        await press(model)
        XCTAssertEqual(seen, ["pose false false", "oneAfter true true"])
        XCTAssertFalse(model.isTakingOneAfter)
        let times = model.camera.times
        for (from, to) in [(1, 2), (2, 3)] {
            let wait = times[from].duration(to: times[to])
            XCTAssertGreaterThan(wait, .seconds(0.55))
            XCTAssertLessThan(wait, .seconds(0.9))
        }
    }

    /// The counter under the camera is drawn again as soon as a try is used.
    func testTheCounterOnScreenFollows() async {
        let model = await open()
        model.choose(.beach)
        nonisolated(unsafe) var isDrawnAgain = false
        withObservationTracking { _ = model.status(for: model.look) } onChange: { isDrawnAgain = true }
        await press(model)
        XCTAssertTrue(isDrawnAgain)
    }

    /// Nothing went out for a picture that failed, and it cost no try.
    func testAPhotoThatFails() async {
        let model = await open()
        model.choose(.beach)
        for isPair in [false, true] {
            model.prefs.oneAfter = isPair
            model.camera.failing = [.only, .pose]
            await press(model)
            XCTAssertEqual(model.problem, "noPicture")
            XCTAssertNil(model.finished)
            model.camera.failing = []
            LookRenderer.fails = true
            await press(model)
            XCTAssertEqual(model.problem, "noPicture")
            LookRenderer.fails = false
        }
        XCTAssertFalse(model.camera.asked.contains("oneAfter auto"), "no second picture without a first")
        model.camera.failing = [.pose]
        model.camera.error = CocoaError(.fileWriteOutOfSpace)
        await press(model)
        XCTAssertEqual(model.problem, "Your iPhone is almost full. Free up some space and try again.")
        model.camera.error = URLError(.unknown)
        await press(model)
        XCTAssertEqual(model.problem, "That didn’t work. Try again. It did not use a free try.")
        XCTAssertEqual(model.access(to: .look(.beach)), .tries(left: 3))
        XCTAssertEqual(model.prefs.picturesTaken, 0)
        XCTAssertTrue(model.album.items.isEmpty)
        await soon("ready") { !model.isTaking }
    }

    func testThePoseIsKeptWhenTheOneAfterFails() async {
        let model = await open()
        model.prefs.oneAfter = true
        model.choose(.beach)
        model.camera.failing = [.oneAfter]
        await press(model)
        XCTAssertNotNil(model.finished)
        XCTAssertNil(model.finished?.after)
        XCTAssertNil(model.problem)
        XCTAssertEqual(model.finished?.note, "That was free try 1 of 3.")
        XCTAssertEqual(model.album.items.count, 1)
    }

    func testPhotosSaysNo() async {
        let model = await open()
        model.prefs.keepPlainCopy = true
        PhotoLibrary.answer = .refused
        await press(model)
        await soon("answered") { model.finished?.saving != .working }
        XCTAssertEqual(model.finished?.saving, .albumOnly)
        XCTAssertEqual(model.album.items.count, 1)
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(PhotoLibrary.added.count, 1, "no plain copy either")
    }

    /// The explanation comes first, and nothing happens until Continue.
    func testTheExplanationComesFirst() async {
        let model = await open()
        PhotoLibrary.hasNotAsked = true
        await press(model)
        XCTAssertEqual(model.headsUp, .photos)
        XCTAssertEqual(PhotoLibrary.added, [])
        XCTAssertEqual(model.finished?.saving, .working)
        model.leaveResult()
        XCTAssertNil(model.payReason, "never while the iPhone may be asking")
        XCTAssertNil(model.finished)
        PhotoLibrary.hasNotAsked = false
        model.continueAfterHeadsUp()
        XCTAssertNil(model.headsUp)
        model.continueAfterHeadsUp() // a second press on Continue does no harm
        await soon("saved") { PhotoLibrary.added.count == 1 }
        XCTAssertNil(model.finished, "a picture that was left stays away")
    }

    func testOldPhotosGetTheYearButNoDate() async throws {
        let model = await open()
        model.chooseYear(2001)
        let isSaved = await model.saveCopy(of: .forTests, look: .look(.mono)) == .saved
        XCTAssertTrue(isSaved)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(model.finished?.item.url), encoding: .utf8), "old photo | mono | 2001 | no date")
        await soon("saved") { model.finished?.saving == .saved }
        XCTAssertEqual(PhotoLibrary.added, ["old photo | mono | 2001 | no date"])
        model.finished = nil
        LookRenderer.fails = true
        let failed = await model.saveCopy(of: .forTests, look: .look(.mono))
        XCTAssertEqual(failed, .failed)
        XCTAssertEqual(model.problem, "noPicture")
        XCTAssertEqual(model.access(to: .look(.mono)), .tries(left: 2))
    }

    // MARK: Clips

    private func film(_ model: AppModel) async {
        model.finished = nil; model.payReason = nil; model.problem = nil
        model.pressButton()
        await soon("filming") { model.camera.isRecording || model.payReason != nil || model.problem != nil }
        guard model.camera.isRecording else { return }
        try? await Task.sleep(for: .milliseconds(20))
        model.pressButton()
        await soon("done") { model.finished != nil || model.problem != nil }
    }

    func testClipsUseTriesToo() async throws {
        let model = await open()
        model.mode = .video
        model.choose(.tape)
        model.chooseYear(2005)
        for used in 1...3 {
            await film(model)
            XCTAssertEqual(model.finished?.note, "That was free try \(used) of 3.")
            XCTAssertEqual(model.finished?.look.id, .tape)
            XCTAssertEqual(model.finished?.item.isVideo, true)
            XCTAssertEqual(model.camera.asked.last, "clip \(today) sound")
        }
        await soon("saved") { model.finished?.saving == .saved }
        XCTAssertEqual(PhotoLibrary.added, ["video", "video", "video"])
        await film(model)
        XCTAssertEqual(model.payReason, .triesUsed(.tape))
        XCTAssertEqual(model.album.items.count, 3)
        model.choose(.flash)
        await film(model)
        XCTAssertNil(model.finished?.note)
    }

    func testTheExplanationComesFirstForAClipToo() async {
        let model = await open()
        model.mode = .video
        PhotoLibrary.hasNotAsked = true
        await film(model)
        await soon("explains") { model.headsUp == .photos }
        XCTAssertEqual(PhotoLibrary.added, [])
        model.continueAfterHeadsUp()
        await soon("saved") { model.finished?.saving == .saved }
    }

    func testTheCameraCannotChangeWhileFilming() async {
        let model = await open()
        model.mode = .video
        model.choose(.tape)
        model.pressButton()
        await soon("filming") { model.camera.isRecording }
        XCTAssertEqual(model.status(for: model.look), "Recording")
        model.choose(.pocket)
        model.chooseYear(1998)
        XCTAssertEqual(model.look.id, .tape)
        XCTAssertEqual(model.prefs.stampYear, 2003)
        model.pressButton()
        await soon("done") { model.finished != nil }
        XCTAssertEqual(model.access(to: .look(.tape)), .tries(left: 2))
    }

    func testClipsThatDoNotHappen() async {
        let model = await open()
        model.mode = .video
        model.choose(.tape)
        CameraController.isNearlyFull = true
        await film(model)
        XCTAssertEqual(model.problem, "Your iPhone is almost full. Free up some space and try again.")
        CameraController.isNearlyFull = false
        model.camera.failing = [.only]
        await film(model)
        XCTAssertEqual(model.problem, "clipFailed")
        XCTAssertNil(model.finished)
        XCTAssertEqual(model.access(to: .look(.tape)), .tries(left: 3))
        model.camera.failing = []
        CameraController.allowsSound = false
        CameraController.hasNotAskedForSound = true
        model.problem = nil
        model.pressButton()
        await soon("explains the microphone") { model.headsUp == .sound }
        XCTAssertFalse(model.camera.isRecording)
        model.camera.state = .idle
        model.continueAfterHeadsUp()
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(model.camera.isRecording, "the camera went away meanwhile")
        model.camera.state = .running
        CameraController.hasNotAskedForSound = false
        await film(model)
        XCTAssertEqual(model.camera.asked.last, "clip \(DateStamp.text(for: .now, year: 2003))", "silent, but filmed")
    }

    // MARK: The plan

    func testWithAPlanNothingIsCounted() async {
        pay()
        let model = await open()
        model.choose(.beach)
        for _ in 1...4 { await press(model); XCTAssertNotNil(model.finished); XCTAssertNil(model.finished?.note) }
        for _ in 1...4 { let isSaved = await model.saveCopy(of: .forTests, look: .look(.beach)) == .saved; XCTAssertTrue(isSaved) }
        XCTAssertEqual(model.status(for: .look(.beach)), "In your plan")
        XCTAssertEqual(model.status(for: .newest), "New, in your plan")
        XCTAssertEqual(model.status(for: .look(.pocket)), "Free")
        store.owned = []
        await model.purchases.refresh()
        XCTAssertEqual(model.access(to: .look(.beach)), .tries(left: 3), "the tries are still there afterwards")
    }

    /// The month runs out and the app stays open. Nobody calls refresh here.
    func testAPlanThatRunsOutWhileTheAppStaysOpen() async {
        for _ in 1...3 { FreeTries(defaults: defaults).use(.look(.beach), paid: false) }
        pay(until: .now + 1)
        let model = await open()
        model.choose(.beach)
        await press(model)
        XCTAssertNotNil(model.finished)
        store.owned = []
        try? await Task.sleep(for: .seconds(1))
        await press(model)
        XCTAssertEqual(model.payReason, .triesUsed(.beach))
        pay(until: .now + 0.3)
        await model.purchases.refresh()
        store.owned = []
        try? await Task.sleep(for: .milliseconds(400))
        let isSaved = await model.saveCopy(of: .forTests, look: .look(.beach)) == .saved
        XCTAssertFalse(isSaved)
    }

    func testComingBackToTheAppLooksAgain() async {
        let model = AppModel(defaults: defaults, folder: folder)
        pay()
        model.becameActive()
        await soon("looked") { model.purchases.isPaid }
        XCTAssertEqual(model.camera.state, .idle, "the welcome screen comes first")
        await model.startShooting()
        XCTAssertTrue(model.prefs.hasStarted)
        model.camera.state = .idle
        model.becameActive()
        await soon("the camera is on again") { model.camera.state == .running }
    }

    func testAFreeCameraNeverWaitsForTheStore() async {
        store.delay = .seconds(3)
        let model = await open(), began = ContinuousClock.now
        await press(model)
        XCTAssertLessThan(began.duration(to: .now), .seconds(1))
        let isSaved = await model.saveCopy(of: .forTests, look: .look(.flip)) == .saved
        XCTAssertTrue(isSaved)
        XCTAssertLessThan(began.duration(to: .now), .seconds(1))
    }

    /// After the first saved picture, once ever, and only when there is a price to show.
    func testThePricePageComesUpOnce() async {
        let model = await open()
        func next(_ model: AppModel) async -> AppModel.PayReason? {
            await press(model)
            await soon("saved") { model.finished?.saving == .saved }
            model.leaveResult()
            return model.payReason
        }
        var reason = await next(model)
        XCTAssertNil(reason, "no price yet")
        await model.purchases.load()
        reason = await next(model)
        XCTAssertEqual(reason, .firstPicture)
        XCTAssertNotNil(model.finished, "the picture waits behind it")
        model.leaveResult()
        XCTAssertNil(model.finished, "a second press always leads on")
        XCTAssertNil(model.payReason)
        pay()
        await model.purchases.refresh()
        reason = await next(model)
        XCTAssertNil(reason, "nothing to sell")
        store.owned = []
        await model.purchases.refresh()
        for _ in model.prefs.picturesTaken..<9 { _ = model.prefs.countPicture() }
        reason = await next(model)
        XCTAssertEqual(model.prefs.picturesTaken, 10)
        XCTAssertNil(reason, "the tenth picture may bring up the rating question")
        reason = await next(model)
        XCTAssertEqual(reason, .firstPicture)
        model.prefs.hasSeenPrices = true
        reason = await next(model)
        XCTAssertNil(reason)
    }

    func testTheRatingQuestionComesOncePerMoment() async {
        let model = await open()
        for _ in 1...9 { await press(model); XCTAssertFalse(model.takeRatingMoment()) }
        await press(model)
        XCTAssertTrue(model.takeRatingMoment())
        XCTAssertFalse(model.takeRatingMoment())
    }

    // MARK: The button

    func testTheTimerBeepsAndCountsDown() async {
        let model = await open()
        model.prefs.timer = .three
        let began = ContinuousClock.now
        await press(model)
        XCTAssertLessThan(began.duration(to: .now), .seconds(3.7))
        XCTAssertEqual(Sounds.beeps, 3)
        XCTAssertNil(model.countdown)
        model.prefs.sounds = false
        await press(model)
        XCTAssertEqual(Sounds.beeps, 3)
    }

    func testPressingTwiceTakesOne() async {
        let model = await open()
        model.prefs.oneAfter = true
        model.pressButton()
        model.pressButton()
        await soon("taking") { model.isOneMoreComing }
        model.pressButton()
        await soon("finished") { model.finished != nil }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.album.items.count, 2)
    }

    // MARK: Album

    func testClipsLeftByACrashAreRescued() async throws {
        try FileManager.default.createDirectory(at: Album.unfinished, withIntermediateDirectories: true)
        for (name, words) in [("good", "video 5"), ("quick", "video 0.8"), ("short", "video 0.5"), ("broken", "rubbish")] {
            try Data(words.utf8).write(to: Album.unfinished.appending(path: "\(name).mov"))
        }
        let model = await open()
        await soon("rescued") { model.album.items.count == 2 }
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(Set(try model.album.items.map { try String(contentsOf: $0.url, encoding: .utf8) }), ["video 5", "video 0.8"])
        XCTAssertTrue(model.album.items.allSatisfy(\.isVideo))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: Album.unfinished.path), [])
        XCTAssertEqual(Set(AppModel(defaults: defaults, folder: folder).album.items), Set(model.album.items)) // both can be moved in the same thousandth of a second
    }

    func testDeletingWhatIsGoneSaysSo() async throws {
        let model = await open()
        await press(model)
        try FileManager.default.removeItem(at: folder)
        model.delete(model.album.items)
        XCTAssertEqual(model.problem, "That couldn’t be deleted. Try again.")
        XCTAssertNotNil(model.finished)
        model.problem = nil
        model.deleteAll()
        XCTAssertEqual(model.problem, "That couldn’t be deleted. Try again.")
    }

    func testTheNewestIsFirst() throws {
        let album = Album(folder: folder)
        let old = try album.add(photo: Data([1]))
        Thread.sleep(forTimeInterval: 0.005)
        let new = try album.add(photo: Data([2]))
        XCTAssertEqual(album.newest, new)
        try Data([1]).write(to: folder.appending(path: "notes.txt"))
        XCTAssertEqual(Album(folder: folder).items, [new, old])
        XCTAssertFalse(new.isVideo)
        // Thousandths of a second since 1970, in every version of the app. Otherwise new pictures would land between old ones.
        XCTAssertEqual(try XCTUnwrap(Double(new.id.prefix { $0 != "-" })) / 1000, Date.now.timeIntervalSince1970, accuracy: 5)
        XCTAssertEqual(try Data(contentsOf: new.url), Data([2]))
    }
}
