import XCTest
import UIKit
@testable import FoldTrip

final class BookMotionTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    func testCornerTouchesBeforeTheStickerAndShadowFlatten() {
        let airborne = BookStickerPose.pose(contact: 0)
        let descending = BookStickerPose.pose(contact: 0.17)
        let corner = BookStickerPose.pose(contact: 0.34)
        let pressing = BookStickerPose.pose(contact: 0.59)
        let pressed = BookStickerPose.pose(contact: 0.84)
        let flat = BookStickerPose.pose(contact: 1)

        XCTAssertEqual(descending.lift, 0.5, accuracy: 0.0001)
        XCTAssertEqual(corner.lift, 0)
        XCTAssertEqual(corner.tilt, -34)
        XCTAssertEqual(corner.opacity, 1)
        XCTAssertEqual(pressing.lift, 0)
        XCTAssertEqual(pressing.tilt, -17, accuracy: 0.0001)
        XCTAssertGreaterThan(pressing.twist, corner.twist)
        XCTAssertEqual(pressed.tilt, 0, accuracy: 0.0001)
        XCTAssertGreaterThan(airborne.shadowDrop, corner.shadowDrop)
        XCTAssertGreaterThan(corner.shadowRadius, pressed.shadowRadius)
        XCTAssertGreaterThan(pressed.shadowRadius, flat.shadowRadius)
        XCTAssertGreaterThan(flat.shadowRadius, 0)
        XCTAssertGreaterThan(flat.shadowDrop, 0)
        XCTAssertEqual(flat, BookStickerPose(lift: 0, tilt: 0, twist: 0, spread: 0, opacity: 1))
        let held = BookStickerPose.pose(contact: 1, held: true)
        XCTAssertLessThan(held.tilt, flat.tilt)
        XCTAssertGreaterThan(held.shadowDrop, flat.shadowDrop)
        XCTAssertEqual(BookStickerPose.pose(contact: 0.34, held: true), corner)
        XCTAssertEqual(BookStickerPose.pose(contact: -1), airborne)
        XCTAssertEqual(BookStickerPose.pose(contact: 2), flat)
    }

    func testPeelReversesLandingAndCanInterruptIt() {
        let item = Decoration(kind: .tape, page: 2)
        let landing = BookStickerMotion(item: item, at: start)
        let peel = BookStickerMotion(item: item, at: start, removing: true)
        for fraction in [0.0, 0.17, 0.34, 0.59, 0.84, 1.0] {
            let up = start.addingTimeInterval(peel.duration * (1 - fraction))
            let down = start.addingTimeInterval(landing.duration * fraction)
            XCTAssertEqual(peel.contact(at: up), landing.contact(at: down), accuracy: 0.0001)
        }
        let halfway = start.addingTimeInterval(landing.duration * 0.5)
        let interrupted = BookStickerMotion(item: item, at: halfway, removing: true, previous: landing)
        XCTAssertEqual(interrupted.contact(at: halfway), landing.contact(at: halfway))
        XCTAssertEqual(interrupted.contact(at: halfway.addingTimeInterval(1)), 0)
        let immediate = BookStickerMotion(item: item, at: start, removing: true, previous: landing)
        XCTAssertEqual(immediate.contact(at: start), 0)
    }

    func testPeelingLastStickerKeepsOnlyThePreviewVolumeAlive() {
        let trip = Trip(title: "Test", days: [])
        let sticker = Decoration(kind: .suitcase, page: 9)
        let peel = BookStickerMotion(item: sticker, at: start, removing: true)
        let preview = peel.preview(of: trip)
        XCTAssertEqual(preview.stickers, [sticker])
        XCTAssertEqual(BookLayout(trip: preview, paper: .a4).sheetCount, 2)
        XCTAssertTrue(trip.stickers.isEmpty)
        XCTAssertEqual(BookLayout(trip: trip, paper: .a4).sheetCount, 1)
    }

    func testPaperAlignsBeforeItsTrailingEdgeSettles() {
        let duration = BookPaperPose.duration
        let first = BookPaperPose.pose(elapsed: -1)
        let middle = BookPaperPose.pose(elapsed: duration * 0.5)
        let aligned = BookPaperPose.pose(elapsed: duration * 0.65)
        let last = BookPaperPose.pose(elapsed: duration)
        XCTAssertEqual(first.blend, 0)
        XCTAssertGreaterThan(first.inset, middle.inset)
        XCTAssertEqual(middle.blend, 0.5, accuracy: 0.0001)
        XCTAssertGreaterThan(aligned.blend, middle.blend)
        XCTAssertEqual(aligned.inset, 0)
        XCTAssertLessThan(first.angle, aligned.angle)
        XCTAssertLessThan(aligned.angle, 0)
        XCTAssertEqual(last, BookPaperPose(blend: 1, angle: 0, inset: 0))
        XCTAssertEqual(BookPaperPose.pose(elapsed: 10), last)
    }

    @MainActor
    func testPreparedPaperSurvivesReleasingThePreviousLayer() async throws {
        let ticket = await BookPaperTexture.load(.ticket)
        let kraft = await BookPaperTexture.load(.kraft)
        let ready = try XCTUnwrap(kraft)
        var preview = BookPaperPreview(current: ready, previous: try XCTUnwrap(ticket), started: start)
        XCTAssertEqual(preview.blendStart, start)
        XCTAssertEqual(preview.previous?.style, .ticket)
        preview.previous = nil
        XCTAssertNil(preview.blendStart)
        XCTAssertEqual(preview.current.style, .kraft)
        XCTAssertTrue(preview.current.image === ready.image)
    }
}
