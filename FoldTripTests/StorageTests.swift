import XCTest
@testable import FoldTrip

final class StorageTests: XCTestCase {
    private func repository() -> Repository {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return Repository(root: url)
    }

    func testDailySevenAndAtomicRecovery() throws {
        let repo = repository()
        let date = Date()
        var library = Library(trips: [Trip(title: "A", days: [TripDay(date: date)])])
        let calendar = Calendar.current
        for i in 0..<10 {
            library.trips[0].title = String(i)
            try repo.write(library)
            let now = try XCTUnwrap(calendar.date(byAdding: .day, value: i, to: date))
            try repo.snapshot(now: now)
            try repo.snapshot(now: now)
        }
        let copies = try repo.backups()
        XCTAssertEqual(copies.count, 7)
        let oldest = try XCTUnwrap(copies.last)
        let recovered = try Archive.decode(Data(contentsOf: oldest))
        XCTAssertEqual(recovered.library?.trips.first?.title, "3")
        var broken = library
        broken.trips[0].days = []
        XCTAssertThrowsError(try repo.write(broken))
        XCTAssertEqual(try repo.read(), library)
    }

    func testRejectMissingPeopleDuplicateDaysAndInvalidAmounts() throws {
        var trip = Trip(title: "One", days: [TripDay(date: Date())])
        trip.expenses = [Expense(title: "A", cents: 120, payer: UUID(), participants: [UUID()])]
        XCTAssertThrowsError(try trip.validate())
        trip.expenses = []
        trip.days.append(trip.days[0])
        XCTAssertThrowsError(try trip.validate())
        trip.days.removeLast()
        trip.days[0].stops = [Stop(minute: 1440, title: "B", cents: -1)]
        XCTAssertThrowsError(try trip.validate())
        XCTAssertThrowsError(try Archive.decode(Data("{}".utf8)))
    }

    @MainActor
    func testPortableBookAndLibraryRoundTrip() async throws {
        let library = Demo.library()
        let trip = try XCTUnwrap(library.trips.first)
        let book = try Archive(trip: trip).encoded()
        XCTAssertEqual(try Archive.decode(book).trip, trip)
        let whole = try Archive(library: library).encoded()
        XCTAssertEqual(try Archive.decode(whole).library, library)
        XCTAssertThrowsError(try Archive(library: library, trip: trip).encoded())
        XCTAssertEqual(LayoutStyle.allCases.filter { !$0.premium }.count, 2)
        XCTAssertGreaterThanOrEqual(StickerKind.allCases.filter { !$0.isTape }.count, 40)
    }
}
