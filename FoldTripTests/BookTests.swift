import XCTest
import UIKit
@testable import FoldTrip

final class BookTests: XCTestCase {
    func testLandscapePaperDimensionsAndFoldingOrder() {
        XCTAssertEqual(Paper.a4.sheetSize.width * 25.4 / 72, 297, accuracy: 0.0001)
        XCTAssertEqual(Paper.a4.sheetSize.height * 25.4 / 72, 210, accuracy: 0.0001)
        XCTAssertEqual(Paper.letter.sheetSize, CGSize(width: 792, height: 612))
        for paper in Paper.allCases {
            let sheet = paper.sheetSize
            let placements = Imposition.slots(in: sheet)
            XCTAssertEqual(placements.map(\.page), [5, 4, 3, 2, 6, 7, 8, 1])
            XCTAssertEqual(placements.map(\.upsideDown), [true, true, true, true, false, false, false, false])
            let size = Imposition.leafSize(in: sheet)
            for (index, placement) in placements.enumerated() {
                XCTAssertEqual(placement.frame.size, size)
                XCTAssertEqual(placement.frame.minX, CGFloat(index % 4) * size.width)
                XCTAssertEqual(placement.frame.minY, CGFloat(index / 4) * size.height)
            }
            let cut = Imposition.slit(in: sheet)
            XCTAssertEqual(cut.start, CGPoint(x: size.width, y: size.height))
            XCTAssertEqual(cut.end, CGPoint(x: 3 * size.width, y: size.height))
        }
    }

    func testOversizedEntryAndUnicodeKeepTheirReadingOrder() {
        let details = String(repeating: "嵐山駅まで 12 minutes 🚂・折り紙の旅 e\u{301}  ", count: 200)
        let day = TripDay(date: Date(), stops: [
            Stop(minute: 520, title: "A", note: details),
            Stop(minute: 620, title: "B")
        ])
        let trip = Trip(title: "Trip", days: [day])
        for paper in Paper.allCases {
            let book = BookLayout(trip: trip, paper: paper)
            XCTAssertGreaterThan(book.sheetCount, 1)
            var notes = ""
            var titles = [String]()
            for page in book.pages {
                guard case .day(_, let entries) = page else { continue }
                XCTAssertLessThanOrEqual(entries.reduce(CGFloat.zero) { $0 + $1.height }, book.leafSize.height - 65)
                for line in entries.flatMap(\.lines) {
                    if case .note(let text) = line { notes += text }
                    if case .title(let text) = line { titles.append(text) }
                }
            }
            XCTAssertEqual(notes, details)
            XCTAssertEqual(titles, ["A", "B"])
        }
    }

    func testOneWholeEntryMovesTogether() {
        let entry = [BookLine.title("x"), BookLine.note("y")]
        let pages = BookLayout.paginate([entry, entry], height: 47)
        XCTAssertEqual(pages.count, 2)
        for page in pages {
            XCTAssertEqual(page.count, 1)
            XCTAssertEqual(page.first?.lines.count, 2)
        }
        XCTAssertEqual(BookLayout.wrap("a\n\nb", width: 150), ["a", "", "b"])
    }

    func testSettlementOptInAndLastPagePlacement() {
        let people = [Person(name: "A"), Person(name: "B")]
        let bill = Expense(title: "Stay", cents: 2100, payer: people[0].id, participants: people.map(\.id))
        let days = (0..<7).map { TripDay(date: Date(timeIntervalSince1970: Double($0) * 86400)) }
        var trip = Trip(title: "Test", days: days, people: people, expenses: [bill])
        let basic = BookLayout(trip: trip, paper: .a4)
        XCTAssertEqual(basic.sheetCount, 2)
        for page in basic.pages {
            if case .settlement = page { XCTFail("Settlement is opt-in") }
        }
        trip.printSplit = true
        let expanded = BookLayout(trip: trip, paper: .a4)
        guard expanded.pages.count == 16,
              case .back = expanded.pages[7],
              case .cover = expanded.pages[8],
              case .settlement(let entries) = expanded.pages[15] else {
            return XCTFail("Expected two independent booklets")
        }
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.lines.first?.text, "B  →  A")
    }

    @MainActor
    func testSampleFitsOneSheetAndExportsBothFormats() async throws {
        let trip = try XCTUnwrap(Demo.library().trips.first)
        XCTAssertEqual(trip.memories.count, 2)
        let preview = BookLayout(trip: trip, paper: .a4)
        XCTAssertEqual(preview.pages.count, 8)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let images = try BookExport.writeImages(trip, paper: .a4, in: folder)
        XCTAssertEqual(images.count, 1)
        let image = try XCTUnwrap(images.first)
        let strip = try XCTUnwrap(UIImage(contentsOfFile: image.path)?.cgImage)
        XCTAssertGreaterThan(strip.height, 8 * strip.width)
        let scale: CGFloat = 300 / 72
        XCTAssertEqual(CGFloat(strip.width), (preview.leafSize.width + 12) * scale, accuracy: 1)
        XCTAssertEqual(CGFloat(strip.height), (preview.leafSize.height * 8 + 7 * 6 + 12) * scale, accuracy: 8)
        for paper in Paper.allCases {
            var sample = trip
            if paper == .letter { sample.days.append(TripDay(date: Date())) }
            let bytes = BookExport.pdf(sample, paper: paper)
            let provider = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
            let document = try XCTUnwrap(CGPDFDocument(provider))
            XCTAssertEqual(document.numberOfPages, paper == .a4 ? 1 : 2)
            for i in 0..<document.numberOfPages {
                let page = try XCTUnwrap(document.page(at: i + 1))
                let media = page.getBoxRect(.mediaBox)
                XCTAssertEqual(media.width, paper.sheetSize.width, accuracy: 0.01)
                XCTAssertEqual(media.height, paper.sheetSize.height, accuracy: 0.01)
            }
        }
    }
}
