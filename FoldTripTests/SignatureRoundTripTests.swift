import XCTest
import UIKit
@testable import FoldTrip

final class SignatureRoundTripTests: XCTestCase {
    private func itinerary() -> Trip {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let days = (1...12).map { day in
            let count = day == 12 ? 8 : 1
            let stops = (1...count).map { Stop(title: "Pier \(day)-\($0)") }
            return TripDay(date: start.addingTimeInterval(Double(day - 1) * 86400), stops: stops)
        }
        return Trip(title: "Salt Marsh Loop", zoneID: "UTC", currency: "USD", days: days)
    }

    private func document(_ data: Data) throws -> CGPDFDocument {
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        return try XCTUnwrap(CGPDFDocument(provider))
    }

    private let width = 832
    private let height = 588

    @MainActor
    private func sheet(_ trip: Trip, volume: Int) throws -> [UInt8] {
        let pdf = try document(BookExport.pdf(trip, paper: .a4, onlyVolume: volume))
        XCTAssertEqual(pdf.numberOfPages, 1)
        let page = try XCTUnwrap(pdf.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        XCTAssertEqual(box.width, Paper.a4.sheetSize.width, accuracy: 0.01)
        XCTAssertEqual(box.height, Paper.a4.sheetSize.height, accuracy: 0.01)
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                              bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.scaleBy(x: CGFloat(width) / box.width, y: CGFloat(height) / box.height)
        context.setFillColor(UIColor.white.cgColor)
        context.fill(box)
        context.drawPDFPage(page)
        return Array(Data(bytes: try XCTUnwrap(context.data), count: width * height))
    }

    @MainActor
    private func foldedMarks(volume: Int, marking pages: [Int]) throws -> [[Int]] {
        var trip = itinerary()
        let plain = try sheet(trip, volume: volume)
        trip.stickers = pages.map { page in
            let cell = page - 1
            return Decoration(kind: .camera, page: page,
                              x: (Double(cell % 4) + 0.5) / 4,
                              y: (Double(cell / 4) + 0.5) / 6, scale: 0.65)
        }
        try trip.validate()
        let marked = try sheet(trip, volume: volume)

        let w = width / 4, h = height / 2
        let readingOrder = [7, 3, 2, 1, 0, 4, 5, 6]
        return readingOrder.map { slot in
            var changes = [Int](repeating: 0, count: 24)
            for y in 0..<h {
                let row = (slot / 4 * h + y) * width + slot % 4 * w
                for x in 0..<w {
                    let pixel = row + x
                    guard abs(Int(plain[pixel]) - Int(marked[pixel])) > 24 else { continue }
                    let cell = (y * 6 / h) * 4 + x * 4 / w
                    changes[slot < 4 ? 23 - cell : cell] += 1
                }
            }
            return changes.indices.filter { changes[$0] >= 25 }.map { $0 + 1 }
        }
    }

    @MainActor
    func testMiddleReprintFoldsBackToPagesNineThroughSixteen() async throws {
        let marks = try foldedMarks(volume: 1, marking: Array(8...17))
        XCTAssertEqual(marks, [[9], [10], [11], [12], [13], [14], [15], [16]])
    }

    @MainActor
    func testTailReprintKeepsItsCoverAndDecoratedMemoWithoutPreviousBack() async throws {
        let marks = try foldedMarks(volume: 2, marking: [16, 17, 23])
        XCTAssertEqual(marks, [[17], [], [], [], [], [], [23], []])
    }

    func testLastDayContinuesAcrossCoversThenLeavesFiveMemoPages() throws {
        let trip = itinerary()
        try trip.validate()
        let pages = BookLayout(trip: trip, paper: .a4).pages
        guard pages.count == 24,
              case .day(11, let first) = pages[14],
              case .back = pages[15], case .cover = pages[16],
              case .day(11, let rest) = pages[17], case .back = pages[23] else {
            return XCTFail("Expected day 12 on pages 15 and 18 across two separate covers")
        }
        func titles(_ blocks: [BookBlock]) -> [String] {
            blocks.flatMap(\.lines).compactMap { line in
                if case .title(let text) = line { return text }
                return nil
            }
        }
        XCTAssertEqual(titles(first), (1...7).map { "Pier 12-\($0)" })
        XCTAssertEqual(titles(rest), ["Pier 12-8"])
        for page in 19...23 {
            guard case .memo = pages[page - 1] else { return XCTFail("Expected memo on page \(page)") }
        }
    }

    @MainActor
    func testDroppingOverflowStopInvalidatesSelectionWhileTwoVolumesRemain() async throws {
        var trip = itinerary()
        let selected = 2
        XCTAssertEqual(BookExport.sheetCount(trip, paper: .a4), 3)
        XCTAssertEqual(try document(BookExport.pdf(trip, paper: .a4, onlyVolume: selected)).numberOfPages, 1)

        trip.days[11].stops.removeLast()
        XCTAssertEqual(BookExport.sheetCount(trip, paper: .a4), 2)
        XCTAssertEqual(try document(BookExport.pdf(trip, paper: .a4)).numberOfPages, 2)
        for index in [selected, Int.min] {
            let data = BookExport.pdf(trip, paper: .a4, onlyVolume: index)
            guard data.isEmpty else { return XCTFail("Invalid volume \(index) returned a printable PDF") }
            XCTAssertThrowsError(try SharePackage(data: data, filename: "Marsh.pdf")) { error in
                guard let issue = error as? TravelIssue, case .save = issue else {
                    return XCTFail("Unexpected share error: \(error)")
                }
            }
        }
    }
}
