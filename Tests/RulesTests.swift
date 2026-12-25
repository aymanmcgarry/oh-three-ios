import XCTest
@testable import OhThree

final class RulesTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "tests")
        defaults.removePersistentDomain(forName: "tests")
    }

    func testThreeCamerasAreFree() {
        XCTAssertGreaterThanOrEqual(CameraLook.all.count, 11)
        XCTAssertEqual(Set(CameraLook.all.map(\.id)), Set(CameraLook.ID.allCases))
        XCTAssertEqual(CameraLook.all.filter(\.isFree).map(\.name), ["Pocket 03", "Party Flash", "Flip Phone"])
        XCTAssertFalse(CameraLook.newest.isFree)
    }

    func testRowGoesRoundAtBothEnds() {
        let row = CameraLook.all
        XCTAssertEqual(CameraLook.neighbour(of: .pocket, steps: -1, in: row), .newest)
        XCTAssertEqual(CameraLook.neighbour(of: CameraLook.newest.id, steps: 1, in: row).id, .pocket)
        XCTAssertEqual(CameraLook.neighbour(of: .pocket, steps: -2, in: row).id, row[row.count - 2].id)
        XCTAssertEqual(CameraLook.neighbour(of: .flash, steps: 1, in: row).id, .flip)
    }

    func testEveryCameraHasItsPicture() {
        for look in CameraLook.all { XCTAssertNotNil(UIImage(named: "camera-\(look.id.rawValue)"), look.name) }
        XCTAssertEqual(Set(CameraLook.all.map(\.name)).count, CameraLook.all.count)
        XCTAssertEqual(Set(CameraLook.all.map(\.backdrop)).count, CameraLook.all.count, "every camera has its own color")
    }

    func testFreeCamerasNeverRunOut() {
        let tries = FreeTries(defaults: defaults), look = CameraLook.look(.flash)
        for _ in 0..<50 { tries.use(look, paid: false) }
        XCTAssertEqual(tries.access(to: look, paid: false), .unlimited)
    }

    func testEveryPaidCameraGivesExactlyThreeTriesOfItsOwn() {
        let tries = FreeTries(defaults: defaults), paid = CameraLook.all.filter { !$0.isFree }
        XCTAssertEqual(paid.count, CameraLook.all.count - 3, "three cameras are free")
        for look in paid {
            for left in [3, 2, 1] {
                XCTAssertEqual(tries.access(to: look, paid: false), .tries(left: left), look.name)
                tries.use(look, paid: false)
            }
            XCTAssertFalse(tries.access(to: look, paid: false).isAllowed, look.name)
            tries.use(look, paid: false)
            XCTAssertEqual(tries.access(to: look, paid: false), .tries(left: 0), look.name)
            XCTAssertEqual(tries.access(to: look, paid: true), .unlimited, look.name)
        }
    }

    /// Closing the app must not hand out new tries.
    func testTriesAreRemembered() {
        let look = CameraLook.look(.tape)
        FreeTries(defaults: defaults).use(look, paid: false)
        XCTAssertEqual(FreeTries(defaults: defaults).access(to: look, paid: false), .tries(left: 2))
    }

    func testPayingLiftsLimitsAndCostsNoTries() {
        let tries = FreeTries(defaults: defaults), look = CameraLook.look(.night)
        tries.use(look, paid: true)
        XCTAssertEqual(tries.access(to: look, paid: true), .unlimited)
        XCTAssertEqual(tries.access(to: look, paid: false), .tries(left: 3))
    }

    func testStamp() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = Date(timeIntervalSince1970: 1_798_070_400) // Dec 24 2026
        XCTAssertEqual(DateStamp.text(for: day, year: 2003, calendar: calendar), "'03 12 24")
        XCTAssertEqual(DateStamp.text(for: day, year: 1998, calendar: calendar), "'98 12 24")
    }

    func testRatingQuestionIsRare() {
        let defaults = UserDefaults(suiteName: "rating")!
        defaults.removePersistentDomain(forName: "rating")
        let asked = (1...300).filter { _ in Preferences(defaults: defaults).countPicture() }
        XCTAssertEqual(asked, [10, 60, 200], "never on first use, and three times at most")
    }

    /// Every update has to open what this first version saved. Never change this list, only add newer ones beside it.
    func testOpensDataSavedByVersion1() {
        let saved: [String: Any] = ["savedDataVersion": 1, "look": "beach", "flash": "off", "timer": 10, "stampOn": false, "stampYear": 1999, "keepPlainCopy": true,
                                    "sounds": false, "picturesTaken": 42, "hasSeenPrices": true, "hasStarted": true, "tries.beach": 2]
        for (key, value) in saved { defaults.set(value, forKey: key) }
        SavedData.update(defaults)
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.look, .beach)
        XCTAssertEqual(prefs.flash, .off)
        XCTAssertEqual(prefs.timer, .ten)
        XCTAssertFalse(prefs.stampOn)
        XCTAssertEqual(prefs.stampYear, 1999)
        XCTAssertTrue(prefs.keepPlainCopy)
        XCTAssertFalse(prefs.sounds)
        XCTAssertEqual(prefs.picturesTaken, 42)
        XCTAssertTrue(prefs.hasSeenPrices)
        XCTAssertTrue(prefs.hasStarted)
        XCTAssertEqual(FreeTries(defaults: defaults).access(to: .look(.beach), paid: false), .tries(left: 1))
        XCTAssertEqual(SavedData.version(defaults), SavedData.current)
    }

    func testSavedDataHasAVersion() {
        SavedData.update(defaults)
        XCTAssertEqual(SavedData.version(defaults), SavedData.current)
        defaults.set(99, forKey: "savedDataVersion")
        SavedData.update(defaults)
        XCTAssertEqual(SavedData.version(defaults), 99, "data from a newer app is left alone")
    }

    func testGoesEasyOnATiredPhone() {
        XCTAssertFalse(CameraController.shouldGoEasy(lowPower: false, heat: .nominal))
        XCTAssertFalse(CameraController.shouldGoEasy(lowPower: false, heat: .fair))
        XCTAssertTrue(CameraController.shouldGoEasy(lowPower: true, heat: .nominal))
        XCTAssertTrue(CameraController.shouldGoEasy(lowPower: false, heat: .serious))
        XCTAssertLessThan(CameraController.liveEdge(easy: true, filming: false), CameraController.liveEdge(easy: false, filming: false))
        XCTAssertGreaterThanOrEqual(CameraController.liveEdge(easy: true, filming: true) * 3 / 4, 720, "a video keeps its full size")
    }

    /// The price page comes up by itself once ever, and never together with the rating question.
    func testPricePageIsRememberedForGood() {
        XCTAssertFalse(Preferences(defaults: defaults).hasSeenPrices)
        Preferences(defaults: defaults).hasSeenPrices = true
        XCTAssertTrue(Preferences(defaults: defaults).hasSeenPrices, "still true after closing the app")
        XCTAssertFalse(Preferences.isRatingMoment(1))
    }

    /// Words can be read on every background: at least 4.5 to 1, the usual rule for small text.
    func testWordsStandOut() {
        func light(_ c: CameraLook.RGB) -> Double {
            func line(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * line(c.red) + 0.7152 * line(c.green) + 0.0722 * line(c.blue)
        }
        func ratio(_ a: CameraLook.RGB, _ b: CameraLook.RGB) -> Double {
            let pair = [light(a), light(b)].sorted()
            return (pair[1] + 0.05) / (pair[0] + 0.05)
        }
        for look in CameraLook.all { XCTAssertGreaterThan(ratio(look.ink, look.backdrop), 4.5, look.name) }
        XCTAssertGreaterThan(ratio(.init(0x240700), .init(0xE23C0B)), 3, "the price page's big headline, which needs 3 to 1")
        for orange: UInt32 in [0xF04A18, 0xF5521F] { XCTAssertGreaterThan(ratio(.init(0x240700), .init(orange)), 4.5, "price page") }
        XCTAssertGreaterThan(ratio(.init(0xFFFFFF), .init(0x0A35EE)), 4.5, "first open")
        XCTAssertGreaterThan(ratio(.init(0x4C5266), .init(0xFFFFFF)), 4.5, "settings")
    }

    func testZoomAndLightStayInRange() {
        let camera = CameraController()
        camera.setZoom(2.5); XCTAssertEqual(camera.zoom, 2.5)
        camera.setZoom(90); XCTAssertEqual(camera.zoom, 4)
        camera.setZoom(0.1); XCTAssertEqual(camera.zoom, 1)
        camera.setBrightness(9); XCTAssertEqual(camera.brightness, 2)
        camera.setBrightness(-9); XCTAssertEqual(camera.brightness, -2)
        camera.aim(at: CGPoint(x: 0.5, y: 0.5)); XCTAssertEqual(camera.brightness, 0, "a new spot starts fresh")
        camera.setZoom(3); camera.setBrightness(1); camera.turnAround()
        XCTAssertEqual(camera.zoom, 1); XCTAssertEqual(camera.brightness, 0)
    }

    func testChoicesAreRemembered() {
        let first = Preferences(defaults: defaults)
        XCTAssertEqual(first.look, .pocket)
        XCTAssertTrue(first.stampOn)
        first.look = .tape; first.stampYear = 2005; first.stampOn = false; first.timer = .ten; first.flash = .off
        let second = Preferences(defaults: defaults)
        XCTAssertEqual(second.look, .tape)
        XCTAssertEqual(second.stampYear, 2005)
        XCTAssertNil(second.stampText)
        XCTAssertEqual(second.timer, .ten)
        XCTAssertEqual(second.flash, .off)
    }

    func testAlbumKeepsNewestFirstAndDeletes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let album = Album(folder: folder)
        let old = try album.add(photo: Data([1]))
        Thread.sleep(forTimeInterval: 0.01)
        let new = try album.add(photo: Data([2]))
        XCTAssertEqual(Album(folder: folder).items, [new, old])
        try album.delete(new)
        XCTAssertEqual(Album(folder: folder).items, [old])
    }

    /// The stamp uses the ordinary calendar and digits wherever the phone is from, and changes at local midnight.
    func testStampAroundTheWorldAndTheClock() {
        func stamp(_ iso: String, _ zone: String) -> String {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            return DateStamp.text(for: ISO8601DateFormatter().date(from: iso)!, year: 2003, calendar: calendar)
        }
        XCTAssertEqual(stamp("2027-01-01T04:59:59Z", "America/New_York"), "'03 12 31")
        XCTAssertEqual(stamp("2027-01-01T05:00:00Z", "America/New_York"), "'03 01 01")
        XCTAssertEqual(stamp("2028-02-29T12:00:00Z", "Europe/London"), "'03 02 29")
        XCTAssertEqual(stamp("2026-12-24T20:00:00Z", "Asia/Tokyo"), "'03 12 25")
        XCTAssertEqual(DateStamp.years.first, 1998)
        XCTAssertEqual(DateStamp.years.last, 2009)
    }

    func testDamagedChoicesFallBack() {
        for key in ["look", "flash", "timer", "stampYear", "stampOn"] { defaults.set("rubbish", forKey: key) }
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.look, .pocket)
        XCTAssertEqual(prefs.flash, .auto)
        XCTAssertEqual(prefs.stampYear, 2003)
        XCTAssertTrue(prefs.stampOn)
    }

    /// A half-written picture and a stray file must not stop the album from opening.
    func testDamagedAlbumStillOpens() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let album = Album(folder: folder)
        let half = try album.add(photo: Data([0xFF, 0xD8, 0xFF, 0xE0]))
        try Data("x".utf8).write(to: folder.appending(path: "notes.txt"))
        try FileManager.default.removeItem(at: album.add(photo: Data([1])).url)
        let reopened = Album(folder: folder)
        XCTAssertEqual(reopened.items, [half])
        let picture = await Thumbnails.make(half, edge: 400)
        XCTAssertNil(picture)
        try reopened.delete(half)
        XCTAssertTrue(reopened.items.isEmpty)
    }

    func testAlbumOfFiveThousandOpensQuickly() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let album = Album(folder: folder)
        for _ in 0..<5000 { try Data([1]).write(to: folder.appending(path: "\(UUID().uuidString).jpg")) }
        let began = Date.now
        album.reload()
        XCTAssertEqual(album.items.count, 5000)
        XCTAssertLessThan(Date.now.timeIntervalSince(began), 2)
        try FileManager.default.removeItem(at: folder)
    }

    /// Everything the app promises to need, and nothing else.
    func testWhatTheAppAsksFor() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let asks = info.keys.filter { $0.hasSuffix("UsageDescription") }
        XCTAssertEqual(Set(asks), ["NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryAddUsageDescription"])
        for ask in asks { XCTAssertTrue((info[ask] as? String ?? "").contains("For example"), "Apple rejects vague reasons: \(ask)") }
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let privacy = try XCTUnwrap(NSDictionary(contentsOf: url))
        XCTAssertEqual(privacy["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((privacy["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
    }

    func testWords() {
        XCTAssertEqual(AppModel.triesLeft(3), "3 free tries left")
        XCTAssertEqual(AppModel.triesLeft(1), "1 free try left")
        XCTAssertEqual(AppModel.triesLeft(0), "No free tries left")
    }

    /// Behind the album or a finished picture nobody sees the live picture, so it isn't drawn. It must come back right after.
    @MainActor
    func testLivePictureRestsWhileHidden() async throws {
        let camera = CameraController()
        var frames = 0
        camera.onFrame = { _ in frames += 1 }
        await camera.start()
        for _ in 0..<100 where frames < 2 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertGreaterThan(frames, 1)
        camera.cover(.album, true)
        camera.cover(.prices, true)
        camera.cover(.prices, false)
        try await Task.sleep(for: .seconds(1))
        let atRest = frames
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(frames, atRest)
        camera.cover(.album, false)
        for _ in 0..<100 where frames < atRest + 2 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertGreaterThan(frames, atRest + 1)
        camera.stop()
    }
}
