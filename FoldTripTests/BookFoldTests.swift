import XCTest
@testable import FoldTrip

final class BookFoldTests: XCTestCase {
    func testReducedMotionShowsEachCompletedStep() {
        XCTAssertEqual(BookFoldPose.resting(step: 0), .columns(center: 0, sides: 0))
        XCTAssertEqual(BookFoldPose.resting(step: 1), .rows(angle: 0))
        XCTAssertEqual(BookFoldPose.resting(step: 2), .cut(fraction: 1, angle: 0))
        XCTAssertEqual(BookFoldPose.resting(step: 3), .overview)
    }

    func testFoldsPressAndReopenInOrder() {
        XCTAssertEqual(BookFoldPose.frame(step: 0, progress: 0.25), .columns(center: 167, sides: 0))
        XCTAssertEqual(BookFoldPose.frame(step: 0, progress: 0.5), .columns(center: 0, sides: 0))
        XCTAssertEqual(BookFoldPose.frame(step: 0, progress: 0.75), .columns(center: 0, sides: 153))
        XCTAssertEqual(BookFoldPose.frame(step: 1, progress: 0.5), .rows(angle: -156))
        for step in 0...2 {
            XCTAssertEqual(BookFoldPose.frame(step: step, progress: 1), BookFoldPose.resting(step: step))
        }
    }

    func testCoverTurnsAfterCrossCloses() {
        XCTAssertEqual(BookFoldPose.frame(step: 3, progress: 0), .push(angle: 0, cover: 0))
        guard case .push(let tilt, let hidden) = BookFoldPose.frame(step: 3, progress: 0.5 / 1.3),
              case .push(let cross, let turning) = BookFoldPose.frame(step: 3, progress: 0.89) else {
            return XCTFail("Expected hinged paper and cover")
        }
        XCTAssertEqual(tilt, 45, accuracy: 0.0001)
        XCTAssertEqual(hidden, 0)
        XCTAssertEqual(cross, 90)
        XCTAssertEqual(turning, 0.5, accuracy: 0.0001)
        XCTAssertEqual(BookFoldPose.frame(step: 3, progress: 1), .push(angle: 90, cover: 1))
    }

    func testTimelineHoldsFinalPoseBeforeReplay() {
        XCTAssertEqual(BookFoldPose.progress(elapsed: -1), 0)
        XCTAssertEqual(BookFoldPose.progress(elapsed: 1.75), 0.5)
        XCTAssertEqual(BookFoldPose.progress(elapsed: 3.5), 1)
        XCTAssertEqual(BookFoldPose.progress(elapsed: 4.2), 1)
        XCTAssertEqual(BookFoldPose.progress(elapsed: 4.3), 0)
    }
}
