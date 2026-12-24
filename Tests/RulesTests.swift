import XCTest
@testable import OhThree

final class RulesTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "tests")
        defaults.removePersistentDomain(forName: "tests")
    }

    func testTenCamerasThreeFree() {
        XCTAssertEqual(CameraLook.firstTen.count, 10)
        XCTAssertEqual(CameraLook.monthly.count, 6)
        XCTAssertEqual(Set(CameraLook.all.map(\.id)).count, CameraLook.ID.allCases.count)
        XCTAssertEqual(CameraLook.all.filter(\.isFree).map(\.name), ["Pocket 03", "Party Flash", "Flip Phone"])
    }

    func testRowGoesRoundAtBothEnds() {
        let ten = CameraLook.firstTen, eleven = calendar("2027-01-10").shelf
        XCTAssertEqual(CameraLook.neighbour(of: .pocket, steps: -1, in: ten).id, .cool)
        XCTAssertEqual(CameraLook.neighbour(of: .cool, steps: 1, in: ten).id, .pocket)
        XCTAssertEqual(CameraLook.neighbour(of: .pocket, steps: -2, in: ten).id, .mono)
        XCTAssertEqual(CameraLook.neighbour(of: .pocket, steps: -1, in: eleven).id, .handheld)
        XCTAssertEqual(CameraLook.neighbour(of: .splash, steps: 1, in: ten).id, .flash, "a camera that is not out counts as the first one")
    }

    private func calendar(_ day: String) -> CameraCalendar {
        CameraCalendar(today: ISO8601DateFormatter().date(from: day + "T12:00:00Z")!)
    }

    /// One camera on the 1st of every month, never two, never early, and none is ever taken away.
    func testOneNewCameraEveryMonth() {
        XCTAssertEqual(CameraLook.monthly.map { CameraCalendar.month(of: $0)!.name }, ["January", "February", "March", "April", "May", "June"])
        XCTAssertEqual(calendar("2026-12-30").shelf.count, 10)
        XCTAssertNil(calendar("2026-12-30").newThisMonth)
        XCTAssertEqual(calendar("2026-12-30").coming.count, 6)
        for (index, look) in CameraLook.monthly.enumerated() {
            let day = calendar(String(format: "2027-%02d-15", index + 1))
            XCTAssertEqual(day.newThisMonth, look)
            XCTAssertEqual(day.shelf.count, 11 + index)
            XCTAssertEqual(day.coming.count, 5 - index)
            XCTAssertTrue(day.isOut(look))
        }
        let later = calendar("2028-03-01")
        XCTAssertEqual(later.shelf.count, 16, "older cameras stay")
        XCTAssertNil(later.newThisMonth)
        XCTAssertFalse(CameraLook.monthly.contains(where: \.isFree))
        XCTAssertEqual(Month(2026, 12).adding(1), Month(2027, 1))
        XCTAssertEqual(Month(2027, 1).adding(25), Month(2029, 2))
    }

    /// Midnight on the phone decides, not midnight in London.
    func testNewCameraArrivesAtLocalMidnight() {
        let moment = ISO8601DateFormatter().date(from: "2027-02-01T03:00:00Z")!
        XCTAssertEqual(Month(of: moment, in: TimeZone(identifier: "America/Chicago")!), Month(2027, 1))
        XCTAssertEqual(Month(of: moment, in: TimeZone(identifier: "Europe/London")!), Month(2027, 2))
    }

    func testEveryCameraHasItsPicture() {
        for look in CameraLook.all { XCTAssertNotNil(UIImage(named: "camera-\(look.id.rawValue)"), look.name) }
        XCTAssertEqual(Set(CameraLook.all.map(\.name)).count, 16)
        XCTAssertEqual(Set(CameraLook.all.map(\.backdrop)).count, 16, "every camera has its own color")
    }

    func testFreeCamerasNeverRunOut() {
        let tries = FreeTries(defaults: defaults), look = CameraLook.look(.flash)
        for _ in 0..<50 { tries.use(look, paid: false) }
        XCTAssertEqual(tries.access(to: look, paid: false), .unlimited)
    }

    func testEveryPaidCameraGivesExactlyThreeTriesOfItsOwn() {
        let tries = FreeTries(defaults: defaults), paid = CameraLook.all.filter { !$0.isFree }
        XCTAssertEqual(paid.count, 13)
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
}
