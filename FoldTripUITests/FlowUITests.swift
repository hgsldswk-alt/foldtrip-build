import XCTest
import UIKit

@MainActor
final class FlowUITests: XCTestCase {
    private func launch(_ demo: String, language: String = "en", locale: String = "en_US") -> XCUIApplication {
        executionTimeAllowance = 900
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", demo, "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        let ready = app.descendants(matching: .any).matching(identifier: "screen-" + demo).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 90), demo)
        return app
    }

    private func capture(_ demo: String, _ name: String, language: String = "en", locale: String = "en_US") {
        let app = launch(demo, language: language, locale: locale)
        defer { app.terminate() }
        if demo == "paste" {
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "pasteCount").firstMatch.waitForExistence(timeout: 10))
        }
        sleep(1)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testShelf() { capture("shelf", "store-01-shelf") }
    func testEdit() { capture("edit", "store-02-edit") }
    func testPaste() { capture("paste", "store-03-paste") }
    func testPages() { capture("pages", "store-04-pages") }
    func testFold() { capture("fold", "store-05-fold") }
    func testPack() { capture("pack", "store-06-pack") }
    func testSplit() { capture("split", "store-07-split") }
    func testToday() { capture("today", "store-08-today") }
    func testMemory() { capture("memory", "store-09-memory") }
    func testShare() { capture("share", "store-10-share") }
    func testPaywall() { capture("paywall", "store-11-paywall") }

    private func localized(_ language: String, _ locale: String, _ tag: String) {
        for (state, name) in [("shelf", "01-shelf"), ("edit", "02-edit"), ("pages", "04-pages")] {
            capture(state, "store-" + tag + "-" + name, language: language, locale: locale)
        }
    }

    func testChineseScreens() { localized("zh-Hans", "zh_CN", "zh") }
    func testJapaneseScreens() { localized("ja", "ja_JP", "ja") }

    func testA4Sheet() throws {
        let trip = try XCTUnwrap(Demo.library().trips.first)
        XCTAssertEqual(trip.memories.count, 2)
        XCTAssertNotNil(ArtCatalog.image(named: "Paper_" + trip.style.rawValue))
        XCTAssertNotNil(ArtCatalog.image(named: "Sticker_train"))
        let pdf = BookExport.pdf(trip, paper: .a4)
        let provider = try XCTUnwrap(CGDataProvider(data: pdf as CFData))
        let document = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(document.numberOfPages, 1)
        let page = try XCTUnwrap(document.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        XCTAssertGreaterThan(box.width, box.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 300 / 72
        format.opaque = true
        let png = UIGraphicsImageRenderer(size: box.size, format: format).pngData { renderer in
            let ctx = renderer.cgContext
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(box)
            ctx.translateBy(x: 0, y: box.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.drawPDFPage(page)
        }
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "store-12-a4sheet"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testChangePaperAndPlaceThenRemoveSticker() {
        let app = launch("pages")
        defer { app.terminate() }

        func waitFor(_ element: XCUIElement, _ condition: String, line: UInt = #line) {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: condition), object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, condition, line: line)
        }

        let ready = "exists == true AND isHittable == true AND isEnabled == true"
        func tapOnPage(_ button: XCUIElement) {
            if !button.waitForExistence(timeout: 2) || !button.isHittable {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.8))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.25))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            waitFor(button, ready)
            button.tap()
        }

        let kraft = app.buttons["bookStyle-kraft"].firstMatch
        tapOnPage(kraft)
        waitFor(kraft, "isSelected == true")
        tapOnPage(app.buttons["openStickerGallery"].firstMatch)
        let suitcase = app.buttons["gallerySticker-suitcase"].firstMatch
        waitFor(suitcase, ready)
        suitcase.tap()
        waitFor(suitcase, "exists == false")

        let remove = app.buttons["removeSticker"].firstMatch
        tapOnPage(remove)
        waitFor(remove, "exists == false")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testEditFlow() {
        let app = launch("shelf")
        defer { app.terminate() }
        app.buttons["openEditor"].firstMatch.tap()
        let addStop = app.buttons["addStop"].firstMatch
        XCTAssertTrue(addStop.waitForExistence(timeout: 15))
        addStop.tap()
        let save = app.buttons["saveStop"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertFalse(save.isEnabled)
        let title = app.descendants(matching: .any).matching(identifier: "stopTitle").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        title.typeText("Museum")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 10), .completed)
        let museum = app.buttons["Museum"].firstMatch
        for _ in 0..<4 {
            if museum.exists && museum.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(museum.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
