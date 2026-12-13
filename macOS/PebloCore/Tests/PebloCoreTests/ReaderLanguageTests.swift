import XCTest
@testable import PebloCore

final class ReaderLanguageTests: XCTestCase {
    func testExplicitLanguageVariants() {
        XCTAssertEqual(ReaderLanguage.resolve("en"), "en")
        XCTAssertEqual(ReaderLanguage.resolve("en-US"), "en")
        XCTAssertEqual(ReaderLanguage.resolve("zh-Hans"), "zh-Hans")
        XCTAssertEqual(ReaderLanguage.resolve("zh-CN"), "zh-Hans")
    }

    func testSystemLanguageVariantsAndFallback() {
        XCTAssertEqual(ReaderLanguage.resolve(preferred: ["zh-CN", "en-US"]), "zh-Hans")
        XCTAssertEqual(ReaderLanguage.resolve(preferred: ["en-US", "zh-CN"]), "en")
        XCTAssertEqual(ReaderLanguage.resolve("fr", preferred: ["zh-CN"]), "en")
        XCTAssertEqual(ReaderLanguage.resolve(preferred: ["fr", "de"]), "en")
    }
}
