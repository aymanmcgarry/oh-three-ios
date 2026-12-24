import XCTest
@testable import OhThree

final class RulesTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "tests")
        defaults.removePersistentDomain(forName: "tests")
    }

    func testTenCamerasThreeFree() {
        XCTAssertEqual(CameraLook.all.count, 10)
        XCTAssertEqual(Set(CameraLook.all.map(\.id)).count, CameraLook.ID.allCases.count)
        XCTAssertEqual(CameraLook.all.filter(\.isFree).map(\.name), ["Pocket 03", "Party Flash", "Flip Phone"])
    }

    func testRowGoesRoundAtBothEnds() {
        XCTAssertEqual(CameraLook.neighbour(of: .pocket, steps: -1).id, .cool)
        XCTAssertEqual(CameraLook.neighbour(of: .cool, steps: 1).id, .pocket)
        XCTAssertEqual(CameraLook.neighbour(of: .pocket, steps: -2).id, .mono)
    }

    func testFreeCamerasNeverRunOut() {
        let tries = FreeTries(defaults: defaults), look = CameraLook.look(.flash)
        for _ in 0..<50 { tries.usePhoto(with: look, paid: false) }
        XCTAssertEqual(tries.photos(with: look, paid: false), .unlimited)
    }

    func testPaidCameraGivesThreePhotosThenStops() {
        let tries = FreeTries(defaults: defaults), look = CameraLook.look(.beach)
        for left in [3, 2, 1] {
            XCTAssertEqual(tries.photos(with: look, paid: false), .tries(left: left))
            XCTAssertTrue(tries.photos(with: look, paid: false).isAllowed)
            tries.usePhoto(with: look, paid: false)
        }
        XCTAssertFalse(tries.photos(with: look, paid: false).isAllowed)
        // Each camera has its own count.
        XCTAssertEqual(tries.photos(with: .look(.mono), paid: false), .tries(left: 3))
    }

    func testPayingLiftsLimitsAndCostsNoTries() {
        let tries = FreeTries(defaults: defaults), look = CameraLook.look(.night)
        tries.usePhoto(with: look, paid: true)
        tries.useVideo(paid: true)
        XCTAssertEqual(tries.photos(with: look, paid: true), .unlimited)
        XCTAssertEqual(tries.videos(paid: true), .unlimited)
        XCTAssertEqual(tries.photos(with: look, paid: false), .tries(left: 3))
        XCTAssertEqual(tries.videos(paid: false), .tries(left: 3))
    }

    func testThreeClips() {
        let tries = FreeTries(defaults: defaults)
        for _ in 0..<5 { tries.useVideo(paid: false) }
        XCTAssertEqual(tries.videos(paid: false), .tries(left: 0))
    }

    func testStamp() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = Date(timeIntervalSince1970: 1_798_070_400) // Dec 24 2026
        XCTAssertEqual(DateStamp.text(for: day, year: 2003, calendar: calendar), "'03 12 24")
        XCTAssertEqual(DateStamp.text(for: day, year: 1998, calendar: calendar), "'98 12 24")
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

    func testWords() {
        XCTAssertEqual(AppModel.count(3, "free photo"), "3 free photos left")
        XCTAssertEqual(AppModel.count(1, "free clip"), "1 free clip left")
        XCTAssertEqual(AppModel.count(0, "free clip"), "No free clips left")
    }
}
