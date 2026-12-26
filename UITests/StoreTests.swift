import XCTest

/// Takes the five screens for the App Store page, in every language. `tools/store_pictures.py` adds the captions.
final class StoreTests: AppCase {
    private var readsFromTheRight = false

    private func goTo(_ camera: String) {
        for _ in 0..<12 where !pickerSays.contains(camera) { readsFromTheRight ? picker.swipeRight() : picker.swipeLeft(); sleep(1) }
        XCTAssertTrue(pickerSays.contains(camera), pickerSays)
    }

    private func setYear(_ place: Double, keepAs name: String? = nil) {
        app.buttons["date"].tap()
        let years = app.sliders["year"]
        XCTAssertTrue(years.waitForExistence(timeout: 5))
        // The test's own finger often stops a year or two off, so it looks where it landed and aims that much further.
        let wanted = 1998 + Int((place * 11).rounded())
        func words(_ year: Int) -> String { "'" + String(String(year).suffix(2)) }
        var aim = place
        for _ in 0..<8 {
            years.adjust(toNormalizedSliderPosition: min(max(aim, 0), 1))
            sleep(1)
            guard let landed = (1998...2009).first(where: { app.buttons["date"].label.contains(words($0)) }), landed != wanted else { break }
            aim += Double(wanted - landed) / 11 * 0.7
        }
        XCTAssertTrue(app.buttons["date"].label.contains(words(wanted)), app.buttons["date"].label)
        sleep(1)
        if let name { keep(name) }
        app.buttons["date"].tap()
        XCTAssertTrue(years.waitForNonExistence(timeout: 5))
    }

    /// Back to the camera. The price page comes up once on the way.
    private func leave() {
        app.buttons["next"].tap()
        if app.buttons["closePrices"].waitForExistence(timeout: 4) {
            sleep(1)
            app.buttons["closePrices"].tap()
            XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 5))
            sleep(1)
            app.buttons["next"].tap()
        }
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5))
        sleep(1)
    }

    /// Takes a photo, which also moves the pretend camera on to the next picture.
    private func shoot(isFirst: Bool = false, keepAs name: String? = nil) {
        button.tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        if isFirst { answerSystemQuestion() }
        sleep(3)
        if let name { keep(name) }
        leave()
    }

    private func take(_ language: String) {
        readsFromTheRight = language.hasPrefix("ar")
        // One bright picture for each screen, in this order.
        let samples = (ProcessInfo.processInfo.environment["DEMO_PHOTO"] ?? "").split(separator: ",").map(String.init)
        let order = ["lifeguard", "coaster", "pool", "resort"].compactMap { name in samples.first { $0.contains(name) } }
        app.launchEnvironment["DEMO_PHOTO"] = order.joined(separator: ",")
        app.launchArguments = ["-freshStart", "-AppleLanguages", "(\(language))", "-AppleLocale", language.replacingOccurrences(of: "-", with: "_")]
        openCamera()
        // These screens show one large picture.
        app.buttons["oneAfter"].tap()
        sleep(1)
        // The plain copy is what the last screen is made from.
        app.buttons["options"].tap()
        let plain = app.switches["plainCopy"].firstMatch
        XCTAssertTrue(plain.waitForExistence(timeout: 5))
        plain.switches.firstMatch.exists ? plain.switches.firstMatch.tap() : plain.tap()
        app.buttons["done"].tap()
        sleep(1)

        setYear(5.0 / 11, keepAs: "store-\(language)-1-year")
        shoot(isFirst: true)
        setYear(0)
        shoot(keepAs: "store-\(language)-4-date")
        setYear(5.0 / 11)

        goTo("Cool Blue")
        app.buttons["mode"].tap()
        button.tap()
        answerSystemQuestion()
        // The first recording on a test Mac can take a while to begin, and 0:00 on the counter looks broken.
        let counter = app.descendants(matching: .any)["counter"].firstMatch
        let isRunning = expectation(for: NSPredicate(format: "label MATCHES '.*[1-9].*'"), evaluatedWith: counter)
        XCTAssertEqual(XCTWaiter().wait(for: [isRunning], timeout: 60), .completed)
        sleep(5)
        keep("store-\(language)-3-video")
        button.tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        sleep(2)
        leave()
        app.buttons["mode"].tap()
        shoot()

        goTo("Summer 01")
        keep("store-\(language)-2-cameras")
        shoot()

        app.buttons["album"].tap()
        XCTAssertTrue(app.buttons["oldPhoto"].waitForExistence(timeout: 5))
        app.buttons["oldPhoto"].tap()
        // The picker belongs to iOS, so it only takes taps by position. The newest picture comes first.
        let first = app.images.matching(NSPredicate(format: "identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 60))
        sleep(1)
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["comparison"].firstMatch.waitForExistence(timeout: 25))
        sleep(1)
        keep("store-\(language)-5-old-photo")
    }

    func testEnglish() { take("en-US") }
    func testMexico() { take("es-MX") }
    func testBrazil() { take("pt-BR") }
    func testJapan() { take("ja-JP") }
    func testGermany() { take("de-DE") }
    func testFrance() { take("fr-FR") }
    func testSpain() { take("es-ES") }
    func testItaly() { take("it-IT") }
    func testKorea() { take("ko-KR") }
    func testTaiwan() { take("zh-Hant-TW") }
    func testArabic() { take("ar-SA") }
}
