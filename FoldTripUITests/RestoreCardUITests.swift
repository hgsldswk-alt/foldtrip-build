import XCTest

final class RestoreCardUITests: XCTestCase {
    func testBackupReviewIdentifiesTheSourceAndSkippedFileInThreeLanguages() {
        continueAfterFailure = false
        for (language, locale, label, expected) in [("en", "en_US", "Restore backup", "Kyoto in bloom"),
                                                    ("zh-Hans", "zh_CN", "恢复备份", "京都赏樱小旅行"),
                                                    ("ja", "ja_JP", "バックアップを復元", "東京さんぽ")] {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "restore-preview", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launch()
            defer { app.terminate() }
            let file = app.staticTexts["restoreFile"]
            XCTAssertTrue(file.waitForExistence(timeout: 8))
            XCTAssertEqual(file.label, "Tokyo.foldbackup")
            XCTAssertTrue(app.staticTexts["restoreCounts"].label.contains("3"))
            XCTAssertTrue(app.staticTexts["restoreCounts"].label.contains("1"))
            XCTAssertTrue(app.staticTexts["restoreBusy"].exists)
            XCTAssertFalse(app.buttons["openEditor"].exists)
            let cancel = app.buttons["restoreCancel"]
            let accept = app.buttons["restoreConfirm"]
            for _ in 0..<4 {
                if accept.isHittable { break }
                app.swipeUp()
            }
            XCTAssertEqual(accept.label, label)
            XCTAssertTrue(accept.isHittable)
            if language == "ja" { accept.tap() } else { cancel.tap() }
            XCTAssertTrue(file.waitForNonExistence(timeout: 5))
            let editor = app.buttons["openEditor"].firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            XCTAssertEqual(editor.label, expected)
        }
    }

    func testExpiredRestoreShowsLiveCountAndNoDestructiveButtonAtLargeType() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "restore-preview", "-restore-expired", "-AppleLanguages", "(en)",
                               "-AppleLocale", "en_US", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        app.launch()
        defer { app.terminate() }
        let counts = app.staticTexts["restoreCounts"]
        XCTAssertTrue(counts.waitForExistence(timeout: 8))
        XCTAssertEqual(counts.label, "Books now: 2 · In backup: 1")
        XCTAssertTrue(app.staticTexts["restoreExpired"].exists)
        XCTAssertFalse(app.buttons["restoreConfirm"].exists)
        let close = app.buttons["restoreCancel"]
        for _ in 0..<6 {
            if close.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(close.isHittable)
        close.tap()
        let editor = app.buttons["openEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(editor.label, "Kyoto in bloom")
    }
}
