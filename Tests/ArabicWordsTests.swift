import XCTest
@testable import OhThree

/// Arabic counts in six ways. Each one has to be in the app and be picked for the right numbers.
final class ArabicWordsTests: XCTestCase {
    private func say(_ key: String, _ count: Int) throws -> String {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "ar", withExtension: "lproj"))
        let words = try XCTUnwrap(Bundle(url: folder)).localizedString(forKey: key, value: "missing", table: nil)
        return String(format: words, locale: Locale(identifier: "ar_AE"), count)
    }

    func testCounting() throws {
        let expected = [0: "0 ثانية", 1: "ثانية واحدة", 2: "ثانيتان", 3: "3 ثوانٍ", 10: "10 ثوانٍ", 11: "11 ثانية", 100: "100 ثانية"]
        for (count, words) in expected { XCTAssertEqual(try say("%lld seconds", count), words) }
        XCTAssertEqual(try say("%lld free tries left", 2), "بقيت تجربتان مجانيتان")
        XCTAssertEqual(try say("%lld free tries left", 3), "بقيت 3 تجارب مجانية")
        for key in ["%lld seconds", "Recording, %lld seconds", "%lld free tries left", "Add %lld cameras to your 3 free ones."] {
            let all = try [0, 1, 2, 3, 11, 100].map { try say(key, $0) }
            XCTAssertFalse(all.contains { $0.contains("missing") || $0.contains("%") }, "\(all)")
            XCTAssertEqual(Set(all).count, all.count, "\(all)")
        }
    }
}
