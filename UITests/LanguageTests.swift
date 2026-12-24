import XCTest

/// Walks through the app in each translated language, keeps a picture of every screen, and fails when words are cut off.
final class LanguageTests: AppCase {
    private func walk(_ language: String, start: String, settings: String) throws {
        app.launchArguments = ["-freshStart", "-AppleLanguages", "(\(language))", "-AppleLocale", language.replacingOccurrences(of: "-", with: "_")]
        var cut: [String] = []
        func look(_ screen: String) throws {
            sleep(1)
            keep("70-\(language)-\(screen)")
            try app.performAccessibilityAudit(for: [.textClipped]) { issue in
                cut.append("\(language) \(screen): \(issue.element?.label ?? "no element")")
                return true
            }
        }
        app.launch()
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["start"].label, start)
        try look("1-first-open")
        app.buttons["start"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        try look("2-camera")
        app.buttons["options"].tap()
        XCTAssertTrue(app.buttons["done"].waitForExistence(timeout: 5))
        try look("3-options")
        app.buttons["done"].tap()

        button.tap()
        answerSystemQuestion()
        XCTAssertTrue(app.buttons["next"].waitForExistence(timeout: 25))
        try look("4-photo")
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["buy"].waitForExistence(timeout: 10))
        try look("5-price")
        app.buttons["closePrices"].tap()
        sleep(1)
        app.buttons["next"].tap()
        XCTAssertTrue(app.buttons["next"].waitForNonExistence(timeout: 5))

        app.buttons["options"].tap()
        let row = app.buttons["settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.staticTexts[settings].waitForExistence(timeout: 5))
        try look("6-settings")
        app.buttons["privacy"].tap()
        try look("7-privacy")
        XCTAssertEqual(cut, [], cut.joined(separator: "\n"))
    }

    func testMexico() throws { try walk("es-MX", start: "Empezar", settings: "Configuración") }
    func testBrazil() throws { try walk("pt-BR", start: "Começar", settings: "Ajustes") }
    func testJapan() throws { try walk("ja-JP", start: "撮影を始める", settings: "設定") }
    func testGermany() throws { try walk("de-DE", start: "Loslegen", settings: "Einstellungen") }
    func testFrance() throws { try walk("fr-FR", start: "Commencer", settings: "Réglages") }
    func testSpain() throws { try walk("es-ES", start: "Empezar", settings: "Ajustes") }
    func testItaly() throws { try walk("it-IT", start: "Inizia", settings: "Impostazioni") }
    func testKorea() throws { try walk("ko-KR", start: "촬영 시작", settings: "설정") }
    func testTaiwan() throws { try walk("zh-Hant-TW", start: "開始拍照", settings: "設定") }
}
