import CoreImage
import XCTest
@testable import OhThree

/// The app's own rules at work: tries, choices, dates and the album, the way the screens use them.
/// These also run on Linux, where tools/break_lines.py breaks the app line by line to see that a test notices.
@MainActor
final class ModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var folder: URL!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "model")
        defaults.removePersistentDomain(forName: "model")
        // Other tests leave half-made clips behind, and the app would put those in the album.
        try? FileManager.default.removeItem(at: Album.unfinished)
        folder = FileManager.default.temporaryDirectory.appending(path: "model-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        NSTimeZone.default = .current
    }

    /// The app as it is after opening it, with the camera on. Calling it again is closing the app and opening it.
    private func open() async -> AppModel {
        let model = AppModel(defaults: defaults, folder: folder)
        await model.startShooting()
        model.prefs.oneAfter = false
        XCTAssertFalse(model.purchases.isPaid)
        return model
    }

    private func soon(_ what: String, _ isTrue: () -> Bool) async {
        for _ in 0..<1200 where !isTrue() { try? await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(isTrue(), what)
    }

    /// One press on the big button, until there is a picture, a price page or a problem.
    private func press(_ model: AppModel) async {
        model.finished = nil
        model.payReason = nil
        model.pressButton()
        await soon("the button did something") { model.finished != nil || model.payReason != nil || model.problem != nil }
        await soon("ready for the next press") { !model.isTaking }
        try? await Task.sleep(for: .milliseconds(50))
    }

    private let oldPhoto = CIImage.forTests

    // MARK: Free tries

    func testThreePhotosWithAPaidCameraAndThenThePrices() async {
        let model = await open()
        model.choose(.beach)
        for (used, status) in [(1, "2 free tries left"), (2, "1 free try left"), (3, "No free tries left")] {
            await press(model)
            XCTAssertEqual(model.finished?.note, "That was free try \(used) of 3.")
            XCTAssertEqual(model.status(for: model.look), status)
        }
        await press(model)
        XCTAssertNil(model.finished)
        XCTAssertEqual(model.payReason, .triesUsed(.beach))
        XCTAssertEqual(model.album.items.count, 3)
        // The other paid cameras still have their own three, also after the app was closed.
        let again = await open()
        XCTAssertEqual(again.access(to: .look(.beach)), .tries(left: 0))
        XCTAssertEqual(again.access(to: .look(.silver)), .tries(left: 3))
        XCTAssertEqual(again.access(to: .look(.pocket)), .unlimited)
        await press(again)
        XCTAssertEqual(again.payReason, .triesUsed(.beach), "closing the app gives no new tries")
    }

    func testThreeCopiesWithAPaidCameraAndThenThePrices() async {
        let model = await open(), look = CameraLook.look(.tape)
        for (used, left) in [(1, 2), (2, 1), (3, 0)] {
            let isSaved = await model.saveCopy(of: oldPhoto, look: look) == .saved
            XCTAssertTrue(isSaved)
            XCTAssertEqual(model.finished?.note, "That was free try \(used) of 3.")
            XCTAssertEqual(model.finished?.look, look)
            XCTAssertEqual(model.access(to: look), .tries(left: left))
        }
        let isSaved = await model.saveCopy(of: oldPhoto, look: look) == .saved
        XCTAssertFalse(isSaved, "the fourth one asks for the plan")
        // The camera on the main screen is a free one. The camera picked for the old photo counts.
        XCTAssertTrue(model.look.isFree)
        let fourth = await model.saveCopy(of: oldPhoto, look: look)
        XCTAssertEqual(fourth, .needsPlan)
        model.choose(.tape)
        let withAFreeOne = await model.saveCopy(of: oldPhoto, look: .look(.flip))
        XCTAssertEqual(withAFreeOne, .saved, "and the other way round")
        model.choose(.pocket)
        XCTAssertEqual(model.album.items.count, 4)
        XCTAssertNil(model.problem)
        let again = await open()
        XCTAssertEqual(again.access(to: look), .tries(left: 0))
        // Copies and photos take from the same three.
        again.choose(.tape)
        await press(again)
        XCTAssertEqual(again.payReason, .triesUsed(.tape))
    }

    func testAPairIsOneTry() async {
        let model = await open()
        model.prefs.oneAfter = true
        model.choose(.beach)
        await press(model)
        XCTAssertNotNil(model.finished?.after)
        XCTAssertEqual(model.finished?.items, [model.album.items[1], model.album.items[0]], "the pose comes first")
        XCTAssertEqual(model.finished?.note, "That was free try 1 of 3.")
        XCTAssertEqual(model.access(to: .look(.beach)), .tries(left: 2))
        XCTAssertEqual(model.prefs.picturesTaken, 1)
    }

    func testFreeCamerasAreNeverCounted() async {
        let model = await open()
        model.choose(.flash)
        for _ in 1...4 {
            await press(model)
            XCTAssertNil(model.finished?.note)
            XCTAssertNil(model.payReason)
        }
        for _ in 1...4 {
            let isSaved = await model.saveCopy(of: oldPhoto, look: .look(.flip)) == .saved
            XCTAssertTrue(isSaved)
            XCTAssertNil(model.finished?.note)
        }
        XCTAssertEqual(model.album.items.count, 8)
        XCTAssertEqual(model.prefs.picturesTaken, 8)
        XCTAssertEqual(model.status(for: model.look), "Free")
        for look in CameraLook.all where !look.isFree { XCTAssertEqual(model.access(to: look), .tries(left: 3), look.name) }
    }

    func testStatusWords() async {
        let model = await open()
        XCTAssertEqual(model.status(for: .newest), "New. 3 free tries left")
        XCTAssertEqual(model.status(for: .look(.beach)), "3 free tries left")
        XCTAssertEqual(model.status(for: .look(.pocket)), "Free")
    }

    // MARK: Choices

    /// Every choice is changed from what it was, the app is closed, and every one is still there.
    func testEveryChoiceIsThereAfterAReopening() {
        let first = Preferences(defaults: defaults)
        XCTAssertEqual(first.look, .pocket); first.look = .tape
        XCTAssertEqual(first.flash, .auto); first.flash = .off
        XCTAssertEqual(first.timer, .off); first.timer = .ten
        XCTAssertTrue(first.stampOn); first.stampOn = false
        XCTAssertEqual(first.stampYear, 2003); first.stampYear = 2007
        XCTAssertTrue(first.oneAfter); first.oneAfter = false
        XCTAssertFalse(first.keepPlainCopy); first.keepPlainCopy = true
        XCTAssertTrue(first.sounds); first.sounds = false
        XCTAssertFalse(first.hasSeenPrices); first.hasSeenPrices = true
        XCTAssertFalse(first.hasStarted); first.hasStarted = true
        XCTAssertEqual(first.picturesTaken, 0)
        for _ in 1...3 { XCTAssertFalse(first.countPicture()) }

        let second = Preferences(defaults: defaults)
        XCTAssertEqual(second.look, .tape)
        XCTAssertEqual(second.flash, .off)
        XCTAssertEqual(second.timer, .ten)
        XCTAssertFalse(second.stampOn)
        XCTAssertEqual(second.stampYear, 2007)
        XCTAssertFalse(second.oneAfter)
        XCTAssertTrue(second.keepPlainCopy)
        XCTAssertFalse(second.sounds)
        XCTAssertTrue(second.hasSeenPrices)
        XCTAssertTrue(second.hasStarted)
        XCTAssertEqual(second.picturesTaken, 3)
        // And back again, because a choice that only sticks one way is lost too.
        second.look = .pocket; second.flash = .on; second.timer = .three; second.stampOn = true; second.stampYear = 1998
        second.oneAfter = true; second.keepPlainCopy = false; second.sounds = true
        let third = Preferences(defaults: defaults)
        XCTAssertEqual(third.look, .pocket)
        XCTAssertEqual(third.flash, .on)
        XCTAssertEqual(third.timer, .three)
        XCTAssertTrue(third.stampOn)
        XCTAssertEqual(third.stampYear, 1998)
        XCTAssertTrue(third.oneAfter)
        XCTAssertFalse(third.keepPlainCopy)
        XCTAssertTrue(third.sounds)
    }

    /// The names under which things are kept on the phone. Changing one loses what people had saved, so never change this list.
    func testTheNamesOnThePhoneStayTheSame() {
        let saved: [String: Any] = ["look": "beach", "flash": "on", "timer": 3, "stampOn": false, "stampYear": 1999, "oneAfter": false, "keepPlainCopy": true,
                                    "sounds": false, "picturesTaken": 42, "hasSeenPrices": true, "hasStarted": true, "tries.beach": 2, "savedDataVersion": 1]
        for (key, value) in saved { defaults.set(value, forKey: key) }
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.look, .beach)
        XCTAssertEqual(prefs.flash, .on)
        XCTAssertEqual(prefs.timer, .three)
        XCTAssertFalse(prefs.stampOn)
        XCTAssertEqual(prefs.stampYear, 1999)
        XCTAssertFalse(prefs.oneAfter)
        XCTAssertTrue(prefs.keepPlainCopy)
        XCTAssertFalse(prefs.sounds)
        XCTAssertEqual(prefs.picturesTaken, 42)
        XCTAssertTrue(prefs.hasSeenPrices)
        XCTAssertTrue(prefs.hasStarted)
        XCTAssertEqual(FreeTries(defaults: defaults).access(to: .look(.beach), paid: false), .tries(left: 1))
        XCTAssertEqual(SavedData.version(defaults), 1)
        XCTAssertEqual(SavedData.current, 1, "raise it only together with a step in SavedData, and add a test that opens the older data")
    }

    func testChoosingACameraAndAYearIsRemembered() async {
        let model = await open()
        model.choose(.silver)
        model.chooseYear(2008)
        XCTAssertEqual(model.look.id, .silver)
        let again = await open()
        XCTAssertEqual(again.look.id, .silver)
        XCTAssertEqual(again.prefs.stampYear, 2008)
        XCTAssertTrue(again.prefs.hasStarted)
        XCTAssertEqual(SavedData.version(defaults), SavedData.current)
    }

    func testFlashAndTimerGoRound() {
        XCTAssertEqual([FlashMode.auto, .on, .off].map(\.next), [.on, .off, .auto])
        XCTAssertEqual([FlashMode.auto, .on, .off].map(\.label), ["Auto", "On", "Off"])
        XCTAssertEqual([SelfTimer.off, .three, .ten].map(\.next), [.three, .ten, .off])
        XCTAssertEqual([SelfTimer.off, .three, .ten].map(\.label), ["Off", "3 seconds", "10 seconds"])
        XCTAssertEqual(SelfTimer.allCases.map(\.rawValue), [0, 3, 10])
    }

    // MARK: Date

    /// The date on the picture is the day it is where the person stands. The test Macs run on Greenwich time, so this goes to the two ends of the world:
    /// they are 25 hours apart, so at any moment at least one of them has another day than Greenwich.
    func testTheStampFollowsTheClockOnTheWall() async {
        let prefs = Preferences(defaults: defaults)
        prefs.stampYear = 2005
        var seen: Set<String> = []
        for place in ["Pacific/Kiritimati", "America/Chicago", "Pacific/Pago_Pago"] {
            let zone = TimeZone(identifier: place)!
            NSTimeZone.default = zone
            func today() -> String {
                let words = DateFormatter()
                words.locale = Locale(identifier: "en_US_POSIX")
                words.timeZone = zone
                words.dateFormat = "MM dd"
                return "'05 \(words.string(from: .now))"
            }
            // Once more when midnight fell in between.
            let before = today(), stamp = prefs.stampText
            XCTAssertTrue(stamp == before || stamp == today(), "\(place): \(stamp ?? "none"), but it is \(before)")
            seen.insert(stamp ?? "")
        }
        XCTAssertGreaterThan(seen.count, 1, "somewhere it is another day")
        prefs.stampOn = false
        XCTAssertNil(prefs.stampText)
    }

    func testElevenAtNightInChicago() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let night = ISO8601DateFormatter().date(from: "2026-07-05T04:00:00Z")!
        XCTAssertEqual(DateStamp.text(for: night, year: 2003, calendar: calendar), "'03 07 04")
        NSTimeZone.default = calendar.timeZone
        XCTAssertEqual(DateStamp.text(for: night, year: 2009), "'09 07 04", "without naming a time zone it is the phone's own")
    }

    // MARK: After the picture

    /// The price page comes up on the way to the second picture, once.
    func testPicturesAreCountedAndTheResultCanBeLeft() async {
        let model = await open()
        await press(model)
        XCTAssertEqual(model.prefs.picturesTaken, 1)
        let first = model.finished
        XCTAssertEqual(first?.item, model.album.newest)
        XCTAssertNil(first?.after)
        model.prefs.hasSeenPrices = true
        model.leaveResult()
        XCTAssertNil(model.finished)
        XCTAssertNil(model.payReason)
    }

    func testDeletingOneOfAPairKeepsTheOther() async throws {
        let model = await open()
        model.prefs.oneAfter = true
        await press(model)
        let pose = try XCTUnwrap(model.finished?.item), after = try XCTUnwrap(model.finished?.after)
        model.delete([pose])
        XCTAssertEqual(model.finished?.item, after)
        XCTAssertNil(model.finished?.after)
        XCTAssertEqual(model.album.items, [after])
        XCTAssertFalse(FileManager.default.fileExists(atPath: pose.url.path))
        model.delete([after])
        XCTAssertNil(model.finished)
        XCTAssertTrue(model.album.items.isEmpty)
        let again = await open()
        XCTAssertTrue(again.album.items.isEmpty, "deleted for good")
    }

    func testDeletingAnotherPictureLeavesTheShownOne() async throws {
        let model = await open()
        await press(model)
        let old = try XCTUnwrap(model.finished?.item)
        await press(model)
        let shown = model.finished?.item
        model.delete([old])
        XCTAssertEqual(model.finished?.item, shown)
        model.deleteAll()
        XCTAssertNil(model.finished)
        XCTAssertTrue(model.album.items.isEmpty)
        XCTAssertNil(model.problem)
    }

    func testPicturesAreThereAfterAReopening() async {
        let model = await open()
        await press(model)
        await press(model)
        let again = await open()
        XCTAssertEqual(again.album.items, model.album.items)
        XCTAssertEqual(again.album.items.count, 2)
        XCTAssertEqual(again.prefs.picturesTaken, 2)
    }

    /// "Keep my 3 free cameras" goes back to one that works. "Not now" changes nothing.
    func testLeavingThePrices() async {
        let model = await open()
        model.choose(.beach)
        model.payReason = .asked
        model.keepFreeCameras()
        XCTAssertNil(model.payReason)
        XCTAssertEqual(model.look.id, .beach)
        model.payReason = .triesUsed(.beach)
        model.keepFreeCameras()
        XCTAssertNil(model.payReason)
        XCTAssertEqual(model.look.id, .pocket)
    }

    /// The self timer waits, and a second press calls it off.
    func testTheTimerWaitsAndCanBeCalledOff() async {
        let model = await open()
        model.prefs.sounds = false
        model.prefs.timer = .three
        model.pressButton()
        await soon("it counts") { model.countdown == 3 }
        model.pressButton()
        XCTAssertNil(model.countdown)
        try? await Task.sleep(for: .seconds(1))
        XCTAssertNil(model.finished)
        XCTAssertTrue(model.album.items.isEmpty)
        let began = ContinuousClock.now
        await press(model)
        XCTAssertNotNil(model.finished)
        XCTAssertGreaterThan(began.duration(to: .now), .seconds(2.9))
    }
}
