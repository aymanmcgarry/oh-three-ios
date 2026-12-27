import XCTest
@testable import OhThree

final class RulesTests: XCTestCase {
    func testEveryCameraHasItsPicture() {
        for look in CameraLook.all { XCTAssertNotNil(UIImage(named: "camera-\(look.id.rawValue)"), look.name) }
        XCTAssertEqual(Set(CameraLook.all.map(\.name)).count, CameraLook.all.count)
        XCTAssertEqual(Set(CameraLook.all.map(\.backdrop)).count, CameraLook.all.count, "every camera has its own color")
    }

    func testGoesEasyOnATiredPhone() {
        XCTAssertFalse(CameraController.shouldGoEasy(lowPower: false, heat: .nominal))
        XCTAssertFalse(CameraController.shouldGoEasy(lowPower: false, heat: .fair))
        XCTAssertTrue(CameraController.shouldGoEasy(lowPower: true, heat: .nominal))
        XCTAssertTrue(CameraController.shouldGoEasy(lowPower: false, heat: .serious))
        XCTAssertLessThan(CameraController.liveEdge(easy: true, filming: false), CameraController.liveEdge(easy: false, filming: false))
        XCTAssertGreaterThanOrEqual(CameraController.liveEdge(easy: true, filming: true) * 3 / 4, 720, "a video keeps its full size")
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
