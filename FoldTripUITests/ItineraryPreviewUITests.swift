import XCTest

final class ItineraryPreviewUITests: XCTestCase {
    func testReviewAndCancelBeforeSharingInThreeLanguages() {
        continueAfterFailure = false
        for (language, locale, label) in [("en", "en_US", "Share itinerary file"),
                                          ("zh-Hans", "zh_CN", "分享行程文件"),
                                          ("ja", "ja_JP", "旅程ファイルを共有")] {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "share", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launch()
            defer { app.terminate() }
            let route = app.buttons["shareItinerary"]
            let full = app.buttons["shareFullBook"]
            XCTAssertTrue(route.waitForExistence(timeout: 8))
            XCTAssertTrue(full.exists)
            for _ in 0..<3 {
                if route.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(route.isHittable)
            route.tap()
            let confirm = app.buttons["confirmItinerary"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            XCTAssertEqual(confirm.label, label)
            XCTAssertTrue(app.staticTexts["routeTitle"].exists)
            app.buttons["cancelItinerary"].tap()
            XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
            XCTAssertTrue(full.exists)
        }
    }
}
