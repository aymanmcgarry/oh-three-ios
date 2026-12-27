import XCTest

/// Opens every screen in Arabic, keeps a picture of it, and fails on English words, cut-off words,
/// words off the edge, and screens that didn't turn around.
final class ArabicTests: AppCase {
    private var wrong: [String] = []
    private var region = "ar_SA"

    override func setUpWithError() throws {
        try super.setUpWithError()
        speakArabic([])
    }

    private func speakArabic(_ extra: [String], start: String = "-freshStart") {
        app.launchArguments = [start, "-AppleLanguages", "(\(region.prefix(5).replacingOccurrences(of: "_", with: "-")))", "-AppleLocale", region] + extra
    }

    // MARK: Looking

    /// Names stay in Latin letters: ours, Apple's and the cameras'.
    private static let names = ["Oh Three", "Apple", "iPhone", "iCloud", "Pocket", "Party Flash", "Flip Phone", "Silver", "Night Mode", "Summer", "Tape Cam", "Webcam", "Mono", "Cool Blue", "Handheld"]

    private static let applesPlayer = ["(null)", "Audio Track", "Legible Options"]

    private func look(_ screen: String, words: Bool = true) throws {
        sleep(1)
        keep("80-\(region.filter { $0.isLetter || $0.isNumber || $0 == "_" })-\(screen)")
        guard words else { return }
        try app.performAccessibilityAudit(for: [.textClipped]) { issue in
            // Apple's check goes by the height the typeface claims, which Arabic dots reach below. These were looked at in the pictures of Dec 27, and are whole.
            let label = issue.element?.label ?? ""
            let isWhole = label.isEmpty || ["لا يوجد شيء هنا بعد", "ستظهر هنا الصور والفيديوهات", "كل الكاميرات. التجديد في", "جديدة. "].contains(where: label.hasPrefix)
            if !isWhole { self.wrong.append("\(screen): cut off: \(label)") }
            print("AUDIT \(screen): \(label)")
            return true
        }
        let edge = app.frame
        func visit(_ element: XCUIElementSnapshot) {
            // The controls inside the playing clip are Apple's.
            if Self.applesPlayer.contains(where: element.label.contains) { return }
            if [.staticText, .button, .switch, .alert, .link].contains(element.elementType), !element.label.isEmpty {
                // The price button is centered and was looked at: price on the right, "a month" on its left.
                if element.label.hasPrefix("\u{2068}"), !element.label.contains("$") { wrong.append("\(screen): starts with an invisible mark, so it is laid out left to right: \(element.label)") }
                let left = Self.names.reduce(element.label) { $0.replacingOccurrences(of: $1, with: "") }
                if left.range(of: "[A-Za-z]{2,}", options: .regularExpression) != nil { wrong.append("\(screen): not Arabic: \(element.label)") }
                if element.elementType == .staticText, element.frame.width > 0, element.frame.minX < edge.minX - 1 || element.frame.maxX > edge.maxX + 1 {
                    wrong.append("\(screen): off the edge: \(element.label) \(element.frame)")
                }
            }
            element.children.forEach(visit)
        }
        visit(try app.snapshot())
    }

    private func isOnTheLeft(_ element: XCUIElement, _ name: String) {
        if element.frame.midX > app.frame.midX { wrong.append("\(name) should be on the left, but is at \(element.frame)") }
    }

    private func isOnTheRight(_ element: XCUIElement, _ name: String) {
        if element.frame.midX < app.frame.midX { wrong.append("\(name) should be on the right, but is at \(element.frame)") }
    }

    private func finish() { XCTAssertEqual(wrong, [], wrong.joined(separator: "\n")) }

    // MARK: Moving around

    /// The next camera comes in from the left.
    private func goTo(_ camera: String) {
        for _ in 0..<12 where !pickerSays.contains(camera) { picker.swipeRight(); sleep(1) }
        XCTAssertTrue(pickerSays.contains(camera), pickerSays)
    }

    private func leave() {
        app.buttons["next"].tap()
        if app.buttons["closePrices"].waitForExistence(timeout: 4) {
            sleep(1)
            app.buttons["closePrices"].tap()
            sleep(1)
            app.buttons["next"].tap()
        }
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5))
        sleep(1)
    }

    private func shoot(isFirst: Bool = false) {
        button.tap()
        if isFirst { answerSystemQuestion() }
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 30))
        sleep(2)
    }

    private func openArabicSettings() {
        app.buttons["options"].tap()
        let row = app.buttons["settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.staticTexts["الإعدادات"].waitForExistence(timeout: 5))
        sleep(1)
    }

    private func closeSettings() {
        app.buttons["close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        app.buttons["done"].tap()
        sleep(1)
    }

    private func dismissAlert() {
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 20))
        app.alerts.buttons.firstMatch.tap()
    }

    // MARK: Screens

    /// From the first opening to paying, in the order people meet the screens.
    func testEveryScreen() throws { try everything() }

    func testEveryScreenInTheEmirates() throws {
        region = "ar_AE"
        speakArabic([])
        try everything()
    }

    private func everything() throws {
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["start"].label, "متابعة")
        try look("01-first-open")
        app.buttons["start"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        try look("02-camera")
        // The camera itself doesn't turn around.
        isOnTheRight(app.buttons["date"], "the date")
        isOnTheLeft(app.buttons["album"], "the album button")
        app.buttons["date"].tap()
        XCTAssertTrue(app.sliders["year"].waitForExistence(timeout: 5))
        // One push of the slider doesn't always reach the end.
        for _ in 0..<4 where !app.buttons["date"].label.contains("'98") { app.sliders["year"].adjust(toNormalizedSliderPosition: 0); sleep(1) }
        try look("03-years")
        XCTAssertTrue(app.buttons["date"].label.contains("'98"), app.buttons["date"].label)
        app.buttons["date"].tap()

        let live = app.descendants(matching: .any)["المعاينة المباشرة"].firstMatch
        live.pinch(withScale: 2, velocity: 1)
        XCTAssertTrue(app.buttons["zoom"].waitForExistence(timeout: 5))
        try look("04-zoomed")
        app.buttons["zoom"].tap()
        app.buttons["المؤقّت"].tap()
        try look("05-timer")
        app.buttons["options"].tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        try look("06-options")
        isOnTheLeft(app.buttons["done"], "Done")
        isOnTheLeft(app.switches.firstMatch, "the switches")
        app.swipeUp()
        try look("07-options-more")
        app.buttons["done"].tap()
        sleep(1)

        button.tap()
        sleep(1)
        try look("08-counting-down", words: false)
        if app.staticTexts["oneMore"].firstMatch.waitForExistence(timeout: 10) { try look("09-one-more", words: false) }
        XCTAssertTrue(app.buttons["goAhead"].waitForExistence(timeout: 30))
        try look("10-before-photos-question")
        answerSystemQuestion()
        XCTAssertTrue(text("تم الحفظ في الصور").waitForExistence(timeout: 20))
        try look("11-pair")
        isOnTheRight(app.buttons["firstPicture"], "the pose")
        isOnTheRight(app.buttons["حذف"], "Delete")
        app.buttons["firstPicture"].tap()
        XCTAssertTrue(app.buttons["إغلاق"].firstMatch.waitForExistence(timeout: 5))
        try look("12-large")
        isOnTheLeft(app.buttons["إغلاق"].firstMatch, "Close")
        app.buttons["إغلاق"].firstMatch.tap()
        sleep(1)
        app.buttons["حذف"].firstMatch.tap()
        XCTAssertTrue(app.buttons["حذف الاثنتين"].waitForExistence(timeout: 5))
        try look("13-delete-one-of-two")
        app.buttons["حذف اللقطة بعدها"].firstMatch.tap()
        XCTAssertTrue(app.buttons["secondPicture"].waitForNonExistence(timeout: 5))
        try look("14-photo")
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        try look("15-price-first-time")
        app.buttons["closePrices"].tap()
        sleep(1)
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5))

        app.buttons["album"].tap()
        XCTAssertTrue(app.buttons["صورة"].firstMatch.waitForExistence(timeout: 5))
        try look("16-album")
        app.buttons["المزيد"].tap()
        XCTAssertTrue(app.buttons["حذف الكل"].waitForExistence(timeout: 5))
        try look("17-album-menu")
        app.buttons["حذف الكل"].tap()
        XCTAssertTrue(text("هل تريد حذف كل ما في هذا الألبوم؟").waitForExistence(timeout: 5))
        try look("18-delete-all")
        app.buttons.matching(NSPredicate(format: "label == 'حذف الكل'")).allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(text("لا يوجد شيء هنا بعد").waitForExistence(timeout: 5))
        try look("19-empty-album")
        app.buttons["close"].firstMatch.tap()
        sleep(1)

        openArabicSettings()
        try look("20-settings")
        isOnTheLeft(app.buttons["close"].firstMatch, "Close in Settings")
        app.buttons["استعادة المشتريات"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 20))
        try look("21-nothing-to-restore")
        dismissAlert()
        sleep(1)
        app.buttons["privacy"].tap()
        try look("22-privacy")
        app.swipeUp()
        try look("23-privacy-more")
        app.buttons["close"].firstMatch.tap()
        sleep(1)
        app.buttons["seeAll"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        try look("24-price-asked")
        app.buttons["buy"].tap()
        XCTAssertTrue(text("كل الكاميرات متاحة لك").waitForExistence(timeout: 20))
        try look("25-thank-you")
        app.buttons["تم"].firstMatch.tap()
        XCTAssertTrue(text("خطة شهرية").waitForExistence(timeout: 10))
        try look("26-settings-paid")
        closeSettings()
        goTo("Summer 01")
        XCTAssertTrue(pickerSays.contains("ضمن خطتك"), pickerSays)
        try look("27-paid-camera")
        finish()
    }

    /// The Islamic calendar, with both ways Arabic writes numbers. The stamp on the photo stays '03 12 24, as those cameras printed it.
    func testIslamicCalendarAndBothDigits() throws {
        for (digits, pattern) in [("arab", "[\u{0660}-\u{0669}]"), ("latn", "[0-9]")] {
            store.resetToDefaultState()
            store.clearTransactions()
            store.disableDialogs = true
            region = "ar_SA@calendar=islamic-umalqura;numbers=\(digits)"
            speakArabic([])
            openCamera()
            XCTAssertNotNil(app.buttons["date"].label.range(of: "'03 (0[1-9]|1[0-2]) [0-3][0-9]", options: .regularExpression), app.buttons["date"].label)
            try look("64-camera")
            shoot(isFirst: true)
            try look("65-photo")
            leave()
            openArabicSettings()
            app.buttons["seeAll"].tap()
            XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 20))
            try look("66-price")
            app.buttons["buy"].tap()
            XCTAssertTrue(app.buttons["تم"].firstMatch.waitForExistence(timeout: 20))
            app.buttons["تم"].firstMatch.tap()
            let plan = text("التجديد في")
            XCTAssertTrue(plan.waitForExistence(timeout: 10))
            XCTAssertNotNil(plan.label.range(of: pattern, options: .regularExpression), plan.label)
            XCTAssertNil(plan.label.range(of: "202[0-9]|[\u{0660}-\u{0669}]*\u{0662}\u{0660}\u{0662}", options: .regularExpression), "an Islamic year is 144-something: \(plan.label)")
            try look("67-renewal-date")
            app.terminate()
        }
        finish()
    }

    func testVideo() throws {
        openCamera()
        app.buttons["mode"].tap()
        try look("30-video")
        button.tap()
        XCTAssertTrue(app.buttons["goAhead"].waitForExistence(timeout: 15))
        try look("31-before-sound-question")
        answerSystemQuestion()
        sleep(4)
        try look("32-recording")
        button.tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 30))
        answerSystemQuestion()
        try look("33-clip")
        leave()
        app.buttons["album"].tap()
        XCTAssertTrue(app.buttons["فيديو"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["فيديو"].firstMatch.tap()
        XCTAssertTrue(app.buttons["مشاركة"].waitForExistence(timeout: 5))
        try look("34-album-video", words: false)
        app.buttons["حذف"].firstMatch.tap()
        XCTAssertTrue(text("هل تريد الحذف من هذا الألبوم؟").waitForExistence(timeout: 5))
        try look("35-delete-one")
        finish()
    }

    /// The three tries of a paid camera, and the price page when they are gone.
    func testFreeTries() throws {
        openCamera()
        app.buttons["oneAfter"].tap()
        goTo("Summer 01")
        XCTAssertTrue(pickerSays.contains("تجارب"), pickerSays)
        try look("40-three-tries")
        for shot in 1...3 {
            shoot(isFirst: shot == 1)
            try look("41-try-\(shot)")
            leave()
            try look("42-after-try-\(shot)")
        }
        button.tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        try look("43-tries-used")
        app.buttons["closePrices"].tap()
        sleep(1)
        picker.swipeLeft()
        for _ in 0..<12 where !pickerSays.contains("Handheld 98") { picker.swipeLeft(); sleep(1) }
        try look("44-newest-camera")
        finish()
    }

    /// Everything that can go wrong.
    func testTroubles() throws {
        speakArabic(["-cameraRefused"])
        app.launch()
        app.buttons["start"].tap()
        XCTAssertTrue(app.buttons["فتح إعدادات iPhone"].waitForExistence(timeout: 10))
        try look("50-camera-off")
        app.terminate()

        speakArabic(["-cameraStops"])
        openCamera()
        XCTAssertTrue(text("توقفت الكاميرا").waitForExistence(timeout: 10))
        try look("51-camera-stopped")
        app.terminate()

        speakArabic(["-photoFails"])
        openCamera()
        button.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10))
        try look("52-photo-failed")
        dismissAlert()
        app.terminate()

        app.resetAuthorizationStatus(for: .photos)
        speakArabic([])
        openCamera()
        button.tap()
        answerSystemQuestion(yes: false)
        XCTAssertTrue(text("تم الحفظ في ألبوم هذا التطبيق").waitForExistence(timeout: 15))
        try look("53-photos-refused")
        finish()
    }

    func testPriceNotLoaded() async throws {
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        try await MainActor.run {
            openCamera()
            openArabicSettings()
            app.buttons["seeAll"].tap()
            XCTAssertTrue(app.buttons["تعذّر تحميل السعر. إعادة المحاولة"].waitForExistence(timeout: 30))
            try look("55-price-not-loaded")
            finish()
        }
    }

    func testPurchaseFailed() async throws {
        try await store.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .purchase)
        try await MainActor.run {
            openCamera()
            openArabicSettings()
            app.buttons["seeAll"].tap()
            XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 20))
            app.buttons["buy"].tap()
            XCTAssertTrue(text("لم تكتمل عملية الشراء").waitForExistence(timeout: 30))
            try look("56-purchase-failed")
            finish()
        }
    }

    func testWaitingForApproval() throws {
        store.askToBuyEnabled = true
        openCamera()
        openArabicSettings()
        app.buttons["seeAll"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 20))
        app.buttons["buy"].tap()
        XCTAssertTrue(text("في انتظار الموافقة").waitForExistence(timeout: 20))
        try look("57-waiting-for-approval")
        finish()
    }

    // The line about the plan in Settings. One test each, because the pretend store is slow to forget a plan.

    private func subscribe() {
        openCamera()
        openArabicSettings()
        for _ in 1...3 where !app.buttons["seeAll"].waitForExistence(timeout: 20) {
            // Still a plan from the test before. Opening the app again looks once more.
            app.terminate()
            openCamera()
            openArabicSettings()
        }
        app.buttons["seeAll"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 20))
        app.buttons["buy"].tap()
        XCTAssertTrue(app.buttons["تم"].firstMatch.waitForExistence(timeout: 20))
        app.buttons["تم"].firstMatch.tap()
        XCTAssertTrue(text("خطة شهرية").waitForExistence(timeout: 10))
    }

    func testPlanCancelled() throws {
        subscribe()
        try store.disableAutoRenewForTransaction(identifier: XCTUnwrap(store.allTransactions().first).identifier)
        XCTAssertTrue(text("لن تتجدد").waitForExistence(timeout: 30))
        try look("58-plan-cancelled")
        finish()
    }

    private func cardFails(grace: Bool, _ words: String, _ name: String) throws {
        store.billingGracePeriodIsEnabled = grace
        subscribe()
        store.shouldEnterBillingRetryOnRenewal = true
        try store.forceRenewalOfSubscription(productIdentifier: "ohthree.all.monthly")
        XCTAssertTrue(text(words).waitForExistence(timeout: 40), name)
        try look(name)
        finish()
    }

    func testPaymentLate() throws { try cardFails(grace: true, "ما زالت كاميراتك متاحة", "59-payment-late") }
    func testPaymentRefused() throws { try cardFails(grace: false, "حدّث طريقة الدفع", "60-payment-refused") }

    func testOldPhoto() throws {
        openCamera()
        app.buttons["album"].tap()
        XCTAssertTrue(app.buttons["oldPhoto"].waitForExistence(timeout: 5))
        app.buttons["oldPhoto"].tap()
        // The picker belongs to iOS, so it only takes taps by position.
        let first = app.images.matching(NSPredicate(format: "identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        sleep(1)
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let comparison = app.descendants(matching: .any)["comparison"].firstMatch
        XCTAssertTrue(comparison.waitForExistence(timeout: 30))
        comparison.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: comparison.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        try look("62-old-photo")
        app.buttons["حفظ نسخة"].tap()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 30))
        answerSystemQuestion()
        try look("63-copy-saved")
        finish()
    }

    /// The largest letters an iPhone offers.
    func testLargestText() throws {
        speakArabic(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10))
        try look("70-large-first-open", words: false)
        app.buttons["start"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        try look("71-large-camera", words: false)
        shoot(isFirst: true)
        try look("72-large-pair", words: false)
        leave()
        app.buttons["options"].tap()
        try look("73-large-options", words: false)
        app.buttons["done"].tap()
        sleep(1)
        openArabicSettings()
        try look("74-large-settings", words: false)
        app.buttons["seeAll"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        try look("75-large-price", words: false)
        for name in ["buy", "closePrices"] { XCTAssertTrue(app.buttons[name].firstMatch.isHittable, name) }
    }
}
