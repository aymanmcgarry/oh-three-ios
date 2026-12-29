import StoreKitTest
import Vision
import XCTest

/// One short test for each part of a screen: every button, every switch and every "only when", with what has to come of it.
/// tools/every_switch.py breaks each of those places one at a time, and tools/who_notices.txt says which test has to fail.
final class ScreenTests: AppCase {
    // MARK: Looking

    private func any(_ name: String) -> XCUIElement { app.descendants(matching: .any)[name].firstMatch }
    private var live: XCUIElement { any("Live picture") }

    /// A piece of the screen as 24 x 24 dots of 0...1, so small noise doesn't count.
    private func dots(_ element: XCUIElement, middle: Bool = false) throws -> [Double] {
        let whole = try XCTUnwrap(element.screenshot().image.cgImage)
        let image = middle ? try XCTUnwrap(whole.cropping(to: CGRect(x: whole.width * 7 / 20, y: whole.height * 2 / 5, width: whole.width * 3 / 10, height: whole.height / 5))) : whole
        var pixels = [UInt8](repeating: 0, count: 24 * 24 * 4)
        let paper = try XCTUnwrap(CGContext(data: &pixels, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        paper.interpolationQuality = .high
        paper.draw(image, in: CGRect(x: 0, y: 0, width: 24, height: 24))
        var all: [Double] = []
        for at in pixels.indices where at % 4 != 3 { all.append(Double(pixels[at]) / 255) }
        return all
    }

    /// 0 is the same picture.
    private func difference(_ a: [Double], _ b: [Double], _ what: String) -> Double {
        var sum = 0.0
        for at in a.indices { sum += abs(a[at] - b[at]) }
        let far = sum / Double(a.count)
        print("AUDIT difference \(what): \(far)")
        return far
    }

    /// How much the dots in the middle differ from each other. An empty box has one color, so it comes out near 0.
    private func variety(_ element: XCUIElement, _ what: String) throws -> Double {
        let all = try dots(element)
        var sum = 0.0
        for color in 0..<3 {
            var some: [Double] = []
            for row in 5..<19 { for column in 5..<19 { some.append(all[(row * 24 + column) * 3 + color]) } }
            let middle = some.reduce(0, +) / Double(some.count)
            for dot in some { sum += abs(dot - middle) }
        }
        let far = sum / Double(14 * 14 * 3)
        print("AUDIT variety \(what): \(far)")
        return far
    }

    /// Looks at the middle of the screen for a while. The pretend camera's picture must be a moving one.
    private func moves(_ what: String) throws -> Bool {
        var last = try dots(app, middle: true)
        for _ in 0..<20 {
            usleep(300_000)
            let now = try dots(app, middle: true)
            if difference(last, now, what) > 0.08 { return true }
            last = now
        }
        return false
    }

    private func light(_ element: XCUIElement) throws -> Double {
        let all = try dots(element)
        return all.reduce(0, +) / Double(all.count)
    }

    /// The words that can be read on the screen itself, also those that VoiceOver says in another way.
    private func read() throws -> String {
        let look = VNRecognizeTextRequest()
        look.recognitionLevel = .accurate
        look.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)).perform([look])
        return (look.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " | ")
    }

    private func waitFor(_ what: String, _ seconds: Double = 5, _ isTrue: () -> Bool) {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end { if isTrue() { return }; usleep(200_000) }
        XCTAssertTrue(isTrue(), what)
    }

    private func shoot(isFirst: Bool = false) {
        button.tap()
        if isFirst { answerSystemQuestion() }
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        sleep(1)
    }

    /// Leaves the finished picture without meeting the price page.
    private func openWithoutThePricePage(_ extra: [String] = []) {
        app.launchArguments += ["-pricesWereSeen"] + extra
        openCamera()
    }

    private func leave() {
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5))
        sleep(1)
    }

    /// The names of the pictures in the album, newest first.
    private func album() -> [String] {
        app.buttons["album"].tap()
        XCTAssertTrue(app.buttons["Use a photo you already have"].waitForExistence(timeout: 5))
        sleep(1)
        let names = app.buttons.matching(NSPredicate(format: "label == 'Photo' OR label == 'Video'")).allElementsBoundByIndex.map(\.identifier)
        app.buttons["close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Use a photo you already have"].waitForNonExistence(timeout: 5), "Close closes the album")
        return names
    }

    // MARK: Deleting one of a pair

    /// The names of both pictures of a pair, from the large view that a press on each one opens.
    private func pair() -> (pose: String, after: String) {
        func open(_ which: String) -> String {
            app.buttons[which].tap()
            XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5), "a press opens it large")
            let large = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Your photo'")).firstMatch
            XCTAssertTrue(large.waitForExistence(timeout: 5))
            let name = large.identifier
            sleep(1)
            app.buttons["Close"].tap()
            XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 5))
            return name
        }
        let both = (open("firstPicture"), open("secondPicture"))
        XCTAssertNotEqual(both.0, both.1); XCTAssertNotEqual(both.0, "")
        return both
    }

    private func delete(_ choice: String) {
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.alerts["Delete from this album?"].waitForExistence(timeout: 5))
        sleep(1)
        app.alerts.buttons[choice].firstMatch.tap()
        // By its name, because a finished picture counts as an alert too.
        XCTAssertTrue(app.alerts["Delete from this album?"].waitForNonExistence(timeout: 5))
    }

    func testDeletingTheOneAfter() {
        openWithoutThePricePage()
        shoot(isFirst: true)
        let (pose, _) = pair()
        delete("Cancel")
        XCTAssertTrue(app.buttons["secondPicture"].exists, "Cancel deletes nothing")
        delete("Delete the one after")
        XCTAssertTrue(app.buttons["secondPicture"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(any(pose).waitForExistence(timeout: 5), "the pose stays on the screen")
        leave()
        XCTAssertEqual(album(), [pose], "and in the album")
    }

    func testDeletingThePose() {
        openWithoutThePricePage()
        shoot(isFirst: true)
        let (_, after) = pair()
        delete("Delete the pose")
        XCTAssertTrue(app.buttons["firstPicture"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(any(after).waitForExistence(timeout: 5), "the one after stays on the screen")
        leave()
        XCTAssertEqual(album(), [after], "and in the album")
    }

    func testDeletingBothOrTheOnlyOne() {
        openWithoutThePricePage()
        shoot(isFirst: true)
        leave()
        let before = album()
        XCTAssertEqual(before.count, 2)
        shoot()
        delete("Delete both")
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5), "nothing left to show")
        XCTAssertEqual(album(), before)
        takeSinglePictures()
        shoot()
        XCTAssertFalse(app.buttons["secondPicture"].exists)
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.alerts.buttons["Delete"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.buttons["Delete both"].exists)
        app.alerts.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(album(), before)
    }

    // MARK: The finished picture

    func testTheFinishedPicture() throws {
        openWithoutThePricePage()
        goToSummer()
        button.tap()
        XCTAssertTrue(app.buttons["goAhead"].waitForExistence(timeout: 25), "says first what the iPhone will ask")
        XCTAssertTrue(text("Next, your iPhone asks about Photos").exists)
        XCTAssertTrue(text("That was free try 1 of 3").exists)
        XCTAssertFalse(text("Saved to Photos").exists, "not saved before the answer")
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["goAhead"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(text("Saved to Photos. That was free try 1 of 3.").waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["next"].label, "Next photo")
        XCTAssertEqual(app.buttons["firstPicture"].label, "The pose"); XCTAssertEqual(app.buttons["secondPicture"].label, "The one after")
        XCTAssertLessThan(app.buttons["firstPicture"].frame.minY, app.buttons["secondPicture"].frame.minY)
        for name in ["firstPicture", "secondPicture"] { XCTAssertGreaterThan(try variety(app.buttons[name], name), 0.03, "the picture is there") }
        app.buttons["Share"].tap()
        XCTAssertTrue(text("2 Images").waitForExistence(timeout: 30), "both are shared")
        let close = app.buttons["Close"].firstMatch
        if close.exists { close.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssertTrue(text("2 Images").waitForNonExistence(timeout: 10))
        leave()
        XCTAssertTrue(pickerSays.contains("2 free tries left"), pickerSays)
    }

    /// While Photos is asked about, a free picture only says that it is being saved.
    func testSavingAndAlbumOnly() {
        openWithoutThePricePage()
        takeSinglePictures()
        button.tap()
        XCTAssertTrue(app.buttons["goAhead"].waitForExistence(timeout: 25))
        XCTAssertTrue(text("Pocket 03, Saving").exists || app.staticTexts["Saving"].exists)
        answerSystemQuestion(yes: false)
        XCTAssertTrue(text("Kept in this app’s album").waitForExistence(timeout: 10))
    }

    // MARK: A clip

    func testAClipPlaysAndIsKept() throws {
        app.launchArguments.append("-movingPicture")
        openWithoutThePricePage()
        XCTAssertTrue(app.buttons["Flash"].exists); XCTAssertTrue(app.buttons["oneAfter"].exists)
        app.buttons["mode"].tap()
        XCTAssertEqual(app.buttons["mode"].label, "Switch to photos"); XCTAssertEqual(button.label, "Start video")
        XCTAssertFalse(app.buttons["Flash"].exists); XCTAssertFalse(app.buttons["oneAfter"].exists)
        button.tap()
        XCTAssertTrue(app.buttons["goAhead"].waitForExistence(timeout: 10))
        XCTAssertTrue(text("Next, your iPhone asks about the microphone").exists)
        answerSystemQuestion()
        waitFor("filming", 10) { button.label == "Stop" }
        XCTAssertTrue(any("counter").exists)
        XCTAssertTrue(pickerSays.contains("Recording"), pickerSays)
        for name in ["options", "Self timer", "Turn camera around", "album", "mode"] { XCTAssertFalse(app.buttons[name].exists, "\(name) while filming") }
        let camera = pickerSays
        picker.swipeLeft()
        sleep(3)
        XCTAssertEqual(pickerSays, camera, "the camera stays the same in the middle of a video")
        button.tap()
        XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 25))
        answerSystemQuestion()
        XCTAssertTrue(text("Saved to Photos").waitForExistence(timeout: 10))
        XCTAssertFalse(any("counter").exists)
        keep("80-clip-starts")
        XCTAssertTrue(try moves("clip"), "it plays by itself")
        sleep(8)
        XCTAssertTrue(try moves("clip after its end"), "it goes round and round")
        keep("81-clip-plays")
        print("AUDIT player: \(app.debugDescription)")
        leave()
        app.buttons["mode"].tap()
        XCTAssertEqual(button.label, "Take photo")
        app.buttons["album"].tap()
        let video = app.buttons["Video"]
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertGreaterThan(try variety(video, "video in the album"), 0.03, "its first frame is there")
        video.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        // The album below has a Close of its own.
        XCTAssertFalse(app.buttons["oldPhoto"].isHittable, "the video covers the album")
        app.buttons.matching(NSPredicate(format: "label == 'Close'")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        waitFor("back in the album") { app.buttons["oldPhoto"].isHittable }
    }

    /// More than a minute of filming, with a clock that runs thirty times as fast. The number on the screen and the one VoiceOver says go on counting.
    func testTheCounterPastAMinute() throws {
        app.launchArguments.append("-quickClock")
        openCamera()
        app.buttons["mode"].tap()
        button.tap()
        answerSystemQuestion(yes: false)
        waitFor("filming", 10) { button.label == "Stop" }
        var last = 0, shown = ""
        func spoken() -> Int { Int(any("counter").label.filter(\.isNumber)) ?? 0 }
        for _ in 0..<40 where last < 150 {
            let now = spoken()
            XCTAssertGreaterThanOrEqual(now, last, "it never goes back")
            last = now
            shown += try read() + " / "
            usleep(300_000)
        }
        XCTAssertGreaterThan(last, 100)
        let numbers = shown.matches(of: #/\b([0-9]{1,2}):([0-5][0-9])\b/#).map { (found) -> Int in
            let minutes = Int(found.output.1) ?? 0, seconds = Int(found.output.2) ?? 0
            return minutes * 60 + seconds
        }
        print("AUDIT counter: said \(last), shown \(numbers)")
        XCTAssertTrue(numbers.contains { (61...last + 20).contains($0) }, "it also shows more than a minute: \(shown)")
        button.tap()
        XCTAssertTrue(app.buttons["Next clip"].waitForExistence(timeout: 25))
    }

    // MARK: The camera

    func testTheButtonsOnTheCamera() throws {
        openWithoutThePricePage(["-longPause"])
        let flash = app.buttons["Flash"], timer = app.buttons["Self timer"], after = app.buttons["oneAfter"]
        XCTAssertEqual(flash.value as? String, "Auto")
        let empty = try dots(app.buttons["album"])
        for wanted in ["On", "Off", "Auto"] { flash.tap(); XCTAssertEqual(flash.value as? String, wanted) }
        for wanted in ["Off", "On"] { after.tap(); XCTAssertEqual(after.value as? String, wanted) }
        for wanted in ["3 seconds", "10 seconds"] { timer.tap(); XCTAssertEqual(timer.value as? String, wanted) }
        XCTAssertTrue(try read().contains("10s"), "the timer button shows its seconds")
        XCTAssertTrue(app.buttons["Take photo"].exists)
        button.tap()
        waitFor("counts down") { button.label == "Cancel timer" }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES '[4-9]|10'")).firstMatch.exists, "the number is on the screen")
        for one in [flash, timer, after, app.buttons["options"], app.buttons["Turn camera around"]] { XCTAssertFalse(one.isEnabled, one.label) }
        button.tap()
        waitFor("called off") { button.label == "Take photo" }
        timer.tap()
        XCTAssertEqual(timer.value as? String, "Off")

        button.tap()
        XCTAssertTrue(app.staticTexts["oneMore"].waitForExistence(timeout: 10))
        for one in [flash, timer, after, app.buttons["options"], app.buttons["Turn camera around"], app.buttons["album"], app.buttons["mode"], button] { XCTAssertFalse(one.isEnabled, one.label) }
        let camera = pickerSays
        picker.swipeLeft()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        answerSystemQuestion()
        leave()
        XCTAssertFalse(app.staticTexts["oneMore"].exists)
        XCTAssertEqual(pickerSays, camera, "the camera stays the same while a picture is taken")
        XCTAssertTrue(flash.isEnabled && app.buttons["album"].isEnabled)
        app.buttons["album"].tap()
        XCTAssertTrue(app.buttons["Photo"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["close"].firstMatch.tap()
        sleep(1)
        XCTAssertGreaterThan(difference(empty, try dots(app.buttons["album"]), "album button before and after"), 0.1, "no longer the sign for an empty album")
        XCTAssertGreaterThan(try variety(app.buttons["album"], "album button"), 0.03, "the album button shows the newest picture")
    }

    func testTheHintAndTheYears() {
        openWithoutThePricePage()
        let hint = text("Tap the date to change the year"), date = app.buttons["date"], years = app.sliders["year"]
        XCTAssertTrue(hint.exists)
        date.tap()
        XCTAssertTrue(years.waitForExistence(timeout: 5))
        XCTAssertFalse(hint.exists, "found it")
        // The finger of the test sometimes stops short of the end.
        for _ in 0..<3 where !date.label.hasPrefix("Date stamp '09") { years.adjust(toNormalizedSliderPosition: 1); sleep(1) }
        XCTAssertTrue(date.label.hasPrefix("Date stamp '09"), date.label)
        date.tap()
        XCTAssertTrue(years.waitForNonExistence(timeout: 5), "a second press puts it away")
        XCTAssertFalse(hint.exists)
        date.tap()
        XCTAssertTrue(years.waitForExistence(timeout: 5))
        live.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(years.waitForNonExistence(timeout: 5), "a press on the picture puts it away too")
        date.tap()
        XCTAssertTrue(years.waitForExistence(timeout: 5))
        app.buttons["Self timer"].tap()
        button.tap()
        XCTAssertTrue(years.waitForNonExistence(timeout: 2), "away while the timer runs")
        date.tap()
        XCTAssertFalse(years.waitForExistence(timeout: 1), "and it stays away")
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        answerSystemQuestion()
        leave()
        XCTAssertFalse(years.exists, "not back by itself")
        // One pair later the app still helps, because it was opened again. After two it doesn't.
        for isThere in [true, false] {
            app.terminate()
            app.launchArguments = ["-sameAsBefore"]
            app.launch()
            XCTAssertTrue(date.waitForExistence(timeout: 10))
            XCTAssertEqual(hint.exists, isThere)
            if !isThere {
                date.tap()
                XCTAssertTrue(years.waitForExistence(timeout: 5))
            }
            button.tap()
            waitFor("no hint while the timer runs", 2) { !hint.exists }
            XCTAssertFalse(app.buttons["next"].exists, "still counting")
            XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
            sleep(1)
            leave()
            XCTAssertFalse(years.exists, "taking a picture puts the years away for good")
        }
    }

    func testACameraThatStopsStartsAgain() {
        app.launchArguments.append("-cameraStops")
        openCamera()
        let words = app.buttons["The camera stopped. Tap to start it again."]
        XCTAssertTrue(words.waitForExistence(timeout: 10))
        XCTAssertFalse(button.isEnabled)
        words.tap()
        XCTAssertTrue(words.waitForNonExistence(timeout: 1.5), "one press starts it")
        XCTAssertTrue(button.isEnabled)
    }

    /// Swiping, and pressing the camera at the side. Afterwards the row is back in its place.
    func testTheRowOfCameras() throws {
        openCamera()
        XCTAssertTrue(pickerSays.contains("Pocket 03"), pickerSays)
        let start = try dots(picker)
        picker.swipeLeft()
        waitFor("one to the right") { pickerSays.contains("Party Flash") }
        sleep(1)
        XCTAssertGreaterThan(difference(start, try dots(picker), "another camera"), 0.03)
        picker.swipeRight()
        waitFor("and back") { pickerSays.contains("Pocket 03") }
        sleep(1)
        XCTAssertLessThan(difference(start, try dots(picker), "back in place"), 0.01)
        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.4)).tap()
        waitFor("the one at the right") { pickerSays.contains("Party Flash") }
        sleep(1)
        picker.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.4)).tap()
        waitFor("the one at the left") { pickerSays.contains("Pocket 03") }
        sleep(1)
        XCTAssertLessThan(difference(start, try dots(picker), "back in place after pressing"), 0.01)
        let middle = picker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        for way in [0.15, -0.15] {
            middle.press(forDuration: 0.1, thenDragTo: picker.coordinate(withNormalizedOffset: CGVector(dx: 0.5 + way, dy: 0.4)), withVelocity: .slow, thenHoldForDuration: 0.5)
            sleep(1)
            XCTAssertTrue(pickerSays.contains("Pocket 03"), "a small nudge changes nothing")
            XCTAssertLessThan(difference(start, try dots(picker), "after a nudge"), 0.01)
        }
    }

    // MARK: Fingers on the live picture

    private var zoom: Double { Double((live.value as? String ?? "").filter { $0.isNumber || $0 == "." }) ?? 0 }

    func testZoom() {
        openCamera()
        XCTAssertEqual(zoom, 1); XCTAssertFalse(app.buttons["zoom"].exists)
        live.pinch(withScale: 1.5, velocity: 1)
        XCTAssertTrue(app.buttons["zoom"].waitForExistence(timeout: 5))
        let once = zoom
        XCTAssertGreaterThan(once, 1.1)
        XCTAssertEqual(app.buttons["zoom"].label, live.value as? String)
        live.pinch(withScale: 1.5, velocity: 1)
        let twice = zoom
        print("AUDIT zoom \(once), then \(twice)")
        XCTAssertGreaterThan(twice, once * 1.15, "the second pinch goes on from the first")
        app.buttons["zoom"].tap()
        XCTAssertTrue(app.buttons["zoom"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(zoom, 1)
        live.pinch(withScale: 1.5, velocity: 1)
        XCTAssertTrue(app.buttons["zoom"].waitForExistence(timeout: 5))
        app.buttons["Turn camera around"].tap()
        XCTAssertTrue(app.buttons["zoom"].waitForNonExistence(timeout: 5), "the other camera starts without zoom")
    }

    /// A press shows the square, a finger moving up from there makes it brighter, down darker.
    func testFocusAndLight() throws {
        openCamera()
        func drag(_ from: Double, _ to: Double) {
            live.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from)).press(forDuration: 0.05, thenDragTo: live.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
            usleep(400_000)
        }
        let plain = try dots(live, middle: true), normal = try light(live)
        drag(0.6, 0.3)
        XCTAssertEqual(try light(live), normal, accuracy: 0.02, "nothing happens without the square")
        let noise = difference(plain, try dots(live, middle: true), "without the square")
        live.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        usleep(400_000)
        let marked = difference(plain, try dots(live, middle: true), "with the square")
        XCTAssertGreaterThan(marked, noise + 0.006)
        drag(0.6, 0.35)
        let bright = try light(live)
        XCTAssertGreaterThan(bright, normal + 0.04)
        drag(0.5, 0.3)
        let brighter = try light(live)
        XCTAssertGreaterThan(brighter, bright + 0.02, "goes on from there")
        drag(0.3, 0.8)
        let dark = try light(live)
        XCTAssertLessThan(dark, bright)
        print("AUDIT light \(normal), \(bright), \(brighter), \(dark)")
        live.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        usleep(400_000)
        XCTAssertEqual(try light(live), normal, accuracy: 0.02, "a new spot starts fresh")
        sleep(4)
        XCTAssertLessThan(difference(plain, try dots(live, middle: true), "after a while"), marked / 2, "the square goes away")
        drag(0.6, 0.3)
        XCTAssertEqual(try light(live), normal, accuracy: 0.02, "and then a finger changes nothing")
        // With the years open, the first press only puts them away.
        app.buttons["date"].tap()
        XCTAssertTrue(app.sliders["year"].waitForExistence(timeout: 5))
        live.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.sliders["year"].waitForNonExistence(timeout: 5))
        drag(0.6, 0.3)
        XCTAssertEqual(try light(live), normal, accuracy: 0.02, "no square came with it")
    }

    // MARK: Old photos

    private func pickAnOldPhoto() {
        let old = app.buttons["oldPhoto"]
        waitFor("the button can be pressed") { old.exists && old.isEnabled && old.isHittable }
        XCTAssertEqual(old.label, "Use a photo you already have")
        old.tap()
        let first = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 60))
        sleep(1)
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Save a copy"].waitForExistence(timeout: 30))
        XCTAssertTrue(any("comparison").waitForExistence(timeout: 30))
        sleep(1)
    }

    /// The camera picked on this page decides, not the one on the main screen.
    func testTheLimitOfTheCameraPickedForAnOldPhoto() {
        app.launchArguments.append("-summerIsUsedUp")
        openCamera()
        XCTAssertTrue(pickerSays.contains("Pocket 03"), pickerSays)
        app.buttons["album"].tap()
        XCTAssertFalse(app.buttons["More"].exists, "nothing to share yet")
        pickAnOldPhoto()
        XCTAssertTrue(pickerSays.contains("Pocket 03"), "starts with the camera from the main screen")
        goToSummer()
        XCTAssertTrue(pickerSays.contains("No free tries left"), pickerSays)
        app.buttons["Save a copy"].tap()
        XCTAssertTrue(app.buttons["Keep my 3 free cameras"].waitForExistence(timeout: 10), "the price page")
        XCTAssertTrue(text("You’ve used your 3 free tries with Summer 01.").exists)
        app.buttons["Keep my 3 free cameras"].tap()
        XCTAssertTrue(app.buttons["Keep my 3 free cameras"].waitForNonExistence(timeout: 5))
        waitFor("a camera that works") { pickerSays.contains("Pocket 03") }
        app.buttons["Save a copy"].tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25), "the album is closed too")
        XCTAssertFalse(app.buttons["secondPicture"].exists)
        answerSystemQuestion()
        XCTAssertFalse(text("free try").exists)
        leaveMeetingThePrices()
        XCTAssertFalse(app.buttons["oldPhoto"].exists, "back at the camera, not in the album")
        waitFor("the camera can be used") { button.isHittable }
    }

    /// The other way round: the main screen's camera is used up, and that is no reason to stop a copy with a free one.
    func testTheRestOfTheOldPhotoPage() throws {
        app.launchArguments.append("-summerIsUsedUp")
        openCamera()
        goToSummer()
        app.buttons["album"].tap()
        pickAnOldPhoto()
        XCTAssertTrue(pickerSays.contains("Summer 01"), "starts with the camera from the main screen: \(pickerSays)")
        let photo = any("comparison"), both = try dots(photo)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: photo.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)))
        let after = try dots(photo)
        XCTAssertGreaterThan(difference(both, after, "all of the after picture"), 0.01)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).press(forDuration: 0.1, thenDragTo: photo.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)))
        let before = try dots(photo)
        XCTAssertGreaterThan(difference(after, before, "all of the before picture"), 0.02)
        picker.swipeRight(); picker.swipeRight()
        sleep(2)
        XCTAssertLessThan(difference(before, try dots(photo), "before stays the same with another camera"), 0.01)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Save a copy"].waitForNonExistence(timeout: 5))
        // The same photo a second time.
        pickAnOldPhoto()
        for _ in 0..<6 where !pickerSays.contains("Pocket 03") { picker.swipeRight(); sleep(1) }
        app.buttons["Save a copy"].tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        answerSystemQuestion()
        leaveMeetingThePrices()
        XCTAssertTrue(pickerSays.contains("Summer 01"), "the main screen keeps its own camera")
    }

    private func leaveMeetingThePrices() {
        app.buttons["next"].tap()
        if app.buttons["closePrices"].waitForExistence(timeout: 3) { sleep(1); app.buttons["closePrices"].tap(); sleep(1); app.buttons["next"].tap() }
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5))
    }

    /// Buying from the old photo page leads back to it, with that camera open.
    func testBuyingForAnOldPhoto() throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        app.launchArguments.append("-summerIsUsedUp")
        openCamera()
        app.buttons["album"].tap()
        pickAnOldPhoto()
        goToSummer()
        app.buttons["Save a copy"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
        buy()
        let back = app.buttons["Back to Summer 01"]
        XCTAssertTrue(back.waitForExistence(timeout: 15))
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        waitFor("still on that camera") { pickerSays.contains("Summer 01, In your plan") }
        waitFor("ready to save") { app.buttons["Save a copy"].exists && app.buttons["Save a copy"].isEnabled }
        app.buttons["Save a copy"].tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        XCTAssertFalse(text("free try").exists)
    }

    // MARK: The price page

    private func openPrices() {
        app.buttons["seeAll"].tap()
        XCTAssertTrue(app.buttons["closePrices"].waitForExistence(timeout: 10))
    }

    /// Without a connection there is no price. The button asks for it again, and then it can be bought.
    func testThePriceLoadsAtTheSecondTry() async throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        await MainActor.run {
            openCamera()
            openSettings()
            openPrices()
            XCTAssertTrue(app.buttons["The price didn’t load. Try again"].waitForExistence(timeout: 25))
            XCTAssertFalse(app.buttons["buy"].exists)
            app.buttons["The price didn’t load. Try again"].tap()
            XCTAssertFalse(app.buttons["buy"].waitForExistence(timeout: 3), "still no connection")
            XCTAssertTrue(app.buttons["The price didn’t load. Try again"].waitForExistence(timeout: 25))
        }
        try await store.setSimulatedError(nil, forAPI: .loadProducts)
        await MainActor.run {
            app.buttons["The price didn’t load. Try again"].tap()
            XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 25), "the button brings the price")
            XCTAssertTrue(app.buttons["buy"].label.contains("4.99 a month"))
            buy()
            XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 20))
        }
    }

    /// The connection came back in the meantime: opening the page is enough.
    func testThePriceLoadsWhenThePageOpens() async throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        await MainActor.run { openCamera(); openSettings(); sleep(5) }
        try await store.setSimulatedError(nil, forAPI: .loadProducts)
        await MainActor.run {
            openPrices()
            XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 25))
        }
    }

    /// A page without a price doesn't count as the one time the prices were shown.
    func testAPageWithoutAPriceIsNotCounted() async throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        await MainActor.run {
            openCamera(); openSettings(); openPrices()
            XCTAssertTrue(app.buttons["The price didn’t load. Try again"].waitForExistence(timeout: 25))
            app.terminate()
        }
        try await store.setSimulatedError(nil, forAPI: .loadProducts)
        await MainActor.run {
            app.launchArguments = ["-sameAsBefore"]
            app.launch()
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            sleep(4)
            shoot(isFirst: true)
            XCTAssertTrue(text("Saved to Photos").waitForExistence(timeout: 10))
            app.buttons["next"].tap()
            XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 5), "this is the first time")
        }
    }

    func testEveryButtonOnThePricePage() {
        openCamera()
        openSettings()
        openPrices()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["buy"].isEnabled)
        XCTAssertTrue(text("Add 8 cameras to your 3 free ones.").exists)
        XCTAssertEqual(app.buttons["closePrices"].label, "Not now")
        app.buttons["Restore"].tap()
        let answer = app.alerts["No active plan was found for this Apple Account."]
        XCTAssertTrue(answer.waitForExistence(timeout: 20))
        answer.buttons["OK"].tap()
        XCTAssertTrue(answer.waitForNonExistence(timeout: 5)); sleep(1); XCTAssertFalse(answer.exists)
        XCTAssertFalse(app.staticTexts["The full set is open"].exists)
        XCTAssertTrue(app.buttons["buy"].isEnabled && app.buttons["Restore"].isEnabled, "ready for the next press")
        app.buttons.matching(NSPredicate(format: "label == 'Privacy' AND identifier != 'privacy'")).firstMatch.tap() // not the one of the settings below
        XCTAssertTrue(text("Your photos stay on your phone").waitForExistence(timeout: 5))
        sleep(1)
        app.buttons.matching(identifier: "close").allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(text("Your photos stay on your phone").waitForNonExistence(timeout: 5))
        app.buttons["closePrices"].tap()
        XCTAssertTrue(app.buttons["closePrices"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["seeAll"].exists)
    }

    func testAPaymentThatFails() async throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .purchase)
        await MainActor.run {
            openCamera(); openSettings(); openPrices()
            XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
            app.buttons["buy"].tap()
            let answer = app.alerts["The purchase didn’t go through. Try again in a moment."]
            XCTAssertTrue(answer.waitForExistence(timeout: 20))
            answer.buttons["OK"].tap()
            XCTAssertTrue(answer.waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["The full set is open"].exists)
            waitFor("ready for the next press") { app.buttons["buy"].isEnabled }
        }
        try await store.setSimulatedError(nil, forAPI: .purchase)
        await MainActor.run {
            // The page takes the next press. The pretend store of iOS 26.2 may go on refusing, though it was told to stop.
            let again = app.alerts["The purchase didn’t go through. Try again in a moment."], thanks = app.staticTexts["The full set is open"]
            app.buttons["buy"].tap()
            waitFor("an answer", 20) { thanks.exists || again.exists }
        }
    }

    /// A parent approves while the note is still on the screen: the note goes, the thank-you comes.
    func testApprovedWhileTheNoteIsOpen() throws {
        store.askToBuyEnabled = true
        openCamera(); openSettings(); openPrices()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
        app.buttons["buy"].tap()
        XCTAssertTrue(app.alerts["Waiting for approval. The cameras unlock by themselves as soon as it’s approved."].waitForExistence(timeout: 10))
        try store.approveAskToBuyTransaction(identifier: XCTUnwrap(store.allTransactions().first).identifier)
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 5))
    }

    // MARK: Settings and options

    /// For a while after a jump out of the app, the app still counts as the one in front. So tests ask the browser instead.
    private let browser = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")

    func testSettingsWithAPlan() throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        openCamera(); openSettings()
        XCTAssertTrue(text("3 cameras, with photos and video").exists); XCTAssertTrue(app.staticTexts["Free"].exists || text("Free").exists)
        XCTAssertFalse(app.buttons["Manage or cancel plan"].exists)
        openPrices()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
        buy()
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["buy"].exists)
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(text("Every camera. Renews ").waitForExistence(timeout: 10))
        XCTAssertTrue(text("Monthly plan").exists); XCTAssertFalse(app.buttons["seeAll"].exists)
        app.buttons["Restore purchase"].tap()
        let answer = app.alerts["Your plan is active, and every camera is open."]
        XCTAssertTrue(answer.waitForExistence(timeout: 20))
        answer.buttons["OK"].tap()
        XCTAssertTrue(answer.waitForNonExistence(timeout: 5)); sleep(1); XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(app.buttons["Restore purchase"].isEnabled)
        let manage = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Manage or cancel plan'")).firstMatch
        let settings = try dots(app)
        // Apple's page isn't part of the app, and iOS 27 even says the button below it can be pressed. So this looks at the screen. Outside the app counts too.
        func isOpen() throws -> Bool { app.state != .runningForeground ? true : difference(settings, try dots(app), "settings and Apple's page") > 0.015 }
        // On iOS 27 Apple's page sometimes doesn't come at all. A second press then has to lead out of the app, to the same page.
        func open(_ name: String) throws {
            manage.tap()
            for _ in 1...8 where try !isOpen() { sleep(2) }
            if try !isOpen() {
                if #unavailable(iOS 27) { XCTFail("Apple's page lies on top") }
                print("AUDIT Apple's page didn't come: \(name)")
                manage.tap()
                XCTAssertTrue(browser.wait(for: .runningForeground, timeout: 60), "the second press opens the page outside")
            }
            keep(name)
        }
        try open("82-apples-plan-page")
        // Closed with Apple's own X, it can be opened again.
        // The page is blank at first, so the X may need a second try.
        if app.state == .runningForeground {
            for _ in 1...8 where try isOpen() {
                sleep(2)
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.895, dy: 0.118)).tap()
                sleep(3)
            }
        } else { app.activate(); sleep(3) }
        keep("82b-back-in-the-settings")
        XCTAssertFalse(try isOpen(), "back in the settings")
        try open("83-apples-plan-page-again")
        if #unavailable(iOS 27) { XCTAssertFalse(browser.wait(for: .runningForeground, timeout: 10), "over the app again, not outside") }
    }

    /// When Apple's page doesn't come, the same page opens outside the app: at the second press, or at once if iOS says that it can't show it.
    func testThePlanPageThatDoesNotCome() throws {
        if #unavailable(iOS 26) { throw XCTSkip("the pretend store answers only inside the app on this version of iOS") }
        let manage = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Manage or cancel plan'")).firstMatch
        app.launchArguments.append("-planPageStays")
        openCamera(); openSettings(); openPrices()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 15))
        buy()
        XCTAssertTrue(app.staticTexts["The full set is open"].waitForExistence(timeout: 20))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(manage.waitForExistence(timeout: 10)); sleep(1)
        manage.tap()
        XCTAssertFalse(browser.wait(for: .runningForeground, timeout: 10), "one press waits for Apple's page")
        manage.tap()
        XCTAssertTrue(browser.wait(for: .runningForeground, timeout: 60), "the second press opens the page outside")
        sleep(5)
        keep("84-plan-page-outside")

        browser.terminate()
        app.terminate()
        app.launchArguments = ["-freshStart", "-planPageFails"]
        openCamera(); openSettings()
        XCTAssertTrue(manage.waitForExistence(timeout: 20)); sleep(1)
        manage.tap()
        XCTAssertTrue(browser.wait(for: .runningForeground, timeout: 60), "opens outside at once")
    }

    func testSettingsWithoutAPlan() {
        openCamera(); openSettings()
        app.buttons["Restore purchase"].tap()
        let answer = app.alerts["No active plan was found for this Apple Account."]
        XCTAssertTrue(answer.waitForExistence(timeout: 20))
        answer.buttons["OK"].tap()
        XCTAssertTrue(answer.waitForNonExistence(timeout: 5)); sleep(1); XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(app.buttons["Restore purchase"].isEnabled, "ready for the next press")
        app.buttons["privacy"].tap()
        XCTAssertTrue(text("Your photos stay on your phone").waitForExistence(timeout: 5))
        sleep(1)
        app.buttons["close"].firstMatch.tap()
        XCTAssertTrue(text("Your photos stay on your phone").waitForNonExistence(timeout: 5))
        sleep(1)
        app.buttons["close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Restore purchase"].waitForNonExistence(timeout: 5))
        sleep(1)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Settings'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Restore purchase"].waitForExistence(timeout: 5), "opens a second time")
        sleep(1)
        app.buttons["close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Restore purchase"].waitForNonExistence(timeout: 5))
        app.buttons["done"].tap()
        XCTAssertTrue(app.buttons["done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(button.isHittable)
    }

    /// Everything picked in the options is there on the camera.
    func testTheOptionsReachTheCamera() {
        func flip(_ name: String) {
            let row = app.switches[name].firstMatch
            for _ in 0..<4 where !row.isHittable { app.swipeUp() }
            let was = row.value as? String
            row.switches.firstMatch.exists ? row.switches.firstMatch.tap() : row.tap()
            waitFor(name) { row.value as? String != was }
        }
        func pick(_ row: String, _ now: String, _ wanted: String) {
            // The camera below has buttons of the same name, on the left.
            guard let menu = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", row, row)).allElementsBoundByIndex.last(where: { $0.frame.minX > 250 }) else { return XCTFail(row) }
            XCTAssertEqual(menu.value as? String, now, row)
            menu.tap()
            let choice = app.buttons[wanted].firstMatch
            for _ in 0..<4 where !(choice.exists && choice.isHittable) { app.swipeUp() }
            XCTAssertTrue(choice.waitForExistence(timeout: 5), "\(row): \(wanted)")
            choice.tap()
            sleep(1)
        }
        openCamera()
        app.buttons["options"].tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(text("Printed on the photo").exists)
        print("AUDIT options: \(app.debugDescription)")
        pick("Flash", "Auto", "On")
        pick("Self timer", "Off", "10 seconds")
        flip("The one after")
        pick("yearPicker", "2003", "2005")
        XCTAssertTrue((any("Stamp example").value as? String ?? "").hasPrefix("'05"))
        flip("plainCopy")
        app.buttons["done"].tap()
        XCTAssertTrue(app.buttons["done"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Flash"].value as? String, "On")
        XCTAssertEqual(app.buttons["Self timer"].value as? String, "10 seconds")
        XCTAssertEqual(app.buttons["oneAfter"].value as? String, "Off")
        XCTAssertTrue(app.buttons["date"].label.hasPrefix("Date stamp '05"), app.buttons["date"].label)
        app.buttons["options"].tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        sleep(1)
        flip("Date stamp")
        XCTAssertFalse(any("Stamp example").exists)
        app.buttons["done"].tap()
        XCTAssertTrue(app.buttons["date"].waitForNonExistence(timeout: 5))
    }

    /// On iOS 27 the answers once took twice the room after the page had moved.
    func testTheOptionsKeepTheirShape() {
        openCamera()
        app.buttons["options"].tap()
        let year = app.buttons["yearPicker"].firstMatch, words = text("Older years look rougher")
        XCTAssertTrue(year.waitForExistence(timeout: 5))
        sleep(1)
        let before = (year.frame.width, words.frame.size)
        XCTAssertLessThan(before.0, 100); XCTAssertGreaterThan(before.0, 40)
        for _ in 0..<2 {
            app.swipeUp()
            sleep(1)
            XCTAssertEqual(year.frame.width, before.0, accuracy: 1)
            XCTAssertEqual(words.frame.width, before.1.width, accuracy: 1); XCTAssertEqual(words.frame.height, before.1.height, accuracy: 1)
            app.swipeDown(velocity: .slow)
            if !app.buttons["done"].exists { app.buttons["options"].tap(); sleep(1) }
        }
        app.swipeUp()
        sleep(1)
        keep("options-after-moving")
    }

    // MARK: The album

    func testTheAlbum() {
        openWithoutThePricePage()
        app.buttons["album"].tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5)); XCTAssertFalse(app.buttons["More"].exists)
        app.buttons["close"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForNonExistence(timeout: 5))
        shoot(isFirst: true)
        leave()
        app.buttons["album"].tap()
        let photos = app.buttons.matching(NSPredicate(format: "label == 'Photo'"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 5)); XCTAssertEqual(photos.count, 2)
        XCTAssertFalse(app.staticTexts["Nothing here yet"].exists)
        sleep(1)
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Share all"].waitForExistence(timeout: 5))
        sleep(1)
        app.buttons["Share all"].tap()
        XCTAssertTrue(text("2 Images").waitForExistence(timeout: 30), "all of them")
        let close = app.buttons["Close"].firstMatch
        if close.exists, close.isHittable { close.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssertTrue(text("2 Images").waitForNonExistence(timeout: 10))
        sleep(1)
        // One of them, large: it is the one that was pressed, and deleting it leads back.
        let names = photos.allElementsBoundByIndex.map(\.identifier)
        photos.element(boundBy: 1).tap()
        XCTAssertTrue(any(names[1]).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        sleep(1)
        delete("Delete")
        waitFor("back in the album") { photos.count == 1 && app.buttons["More"].isHittable }
        XCTAssertEqual(photos.firstMatch.identifier, names[0])
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Delete all"].waitForExistence(timeout: 5))
        sleep(1)
        app.buttons["Delete all"].tap()
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5)); XCTAssertEqual(photos.count, 1)
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Delete all"].waitForExistence(timeout: 5))
        sleep(1)
        app.buttons["Delete all"].tap()
        XCTAssertTrue(app.alerts.buttons["Delete all"].waitForExistence(timeout: 5))
        app.alerts.buttons["Delete all"].tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
    }

    // MARK: Trouble, and leaving the app

    /// The note about a failed photo goes away with OK, and comes back only for the next failure.
    func testTheNoteAboutAFailure() {
        app.launchArguments.append("-photoFails")
        openCamera()
        for _ in 1...2 {
            button.tap()
            XCTAssertTrue(app.alerts["Something went wrong"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.alerts.staticTexts["That photo didn’t come out. It didn’t count as a free try."].exists)
            app.alerts.buttons["OK"].tap()
            XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5)); sleep(1); XCTAssertFalse(app.alerts.firstMatch.exists)
        }
    }

    func testOpeningIPhoneSettings() {
        app.launchArguments.append("-cameraRefused")
        app.launch()
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["Open iPhone Settings"].waitForExistence(timeout: 5))
        app.buttons["Open iPhone Settings"].tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 20))
    }

    /// Out of the app and back: the camera stops meanwhile and runs again afterwards.
    func testLeavingAndComingBack() {
        openCamera()
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        waitFor("the camera runs again", 10) { button.exists && button.isEnabled }
        button.tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
    }
}
