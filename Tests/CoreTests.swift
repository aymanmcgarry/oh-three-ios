import XCTest
@testable import OhThree

/// The rules that need no phone: cameras, tries, dates, and what is kept. They also run on Linux, see tools/linux.
final class CoreTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "core")
        defaults.removePersistentDomain(forName: "core")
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

    /// The price page comes up by itself once ever, and never together with the rating question.
    func testPricePageIsRememberedForGood() {
        XCTAssertFalse(Preferences(defaults: defaults).hasSeenPrices)
        Preferences(defaults: defaults).hasSeenPrices = true
        XCTAssertTrue(Preferences(defaults: defaults).hasSeenPrices, "still true after closing the app")
        XCTAssertFalse(Preferences.isRatingMoment(1))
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
        XCTAssertEqual(DateStamp.defaultYear, 2003)
    }

    func testDamagedChoicesFallBack() {
        for key in ["look", "flash", "timer", "stampYear", "stampOn"] { defaults.set("rubbish", forKey: key) }
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.look, .pocket)
        XCTAssertEqual(prefs.flash, .auto)
        XCTAssertEqual(prefs.stampYear, 2003)
        XCTAssertTrue(prefs.stampOn)
    }

    @MainActor
    func testWords() async {
        XCTAssertEqual(AppModel.triesLeft(3), "3 free tries left")
        XCTAssertEqual(AppModel.triesLeft(1), "1 free try left")
        XCTAssertEqual(AppModel.triesLeft(0), "No free tries left")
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
}
