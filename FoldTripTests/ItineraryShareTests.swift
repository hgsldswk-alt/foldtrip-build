import SwiftUI
import UIKit
import XCTest
@testable import FoldTrip

final class ItineraryShareTests: XCTestCase {
    private enum SetupError: Error { case unisolated }

    @MainActor
    private func source() throws -> Trip {
        var book = Demo.sample(start: Demo.first)
        let cover = try XCTUnwrap(ArtCatalog.image(named: "Scene_alpine")?.jpegData(compressionQuality: 0.8))
        book.cover = cover
        book.style = .snow
        book.scene = .coast
        book.currency = "JPY"
        book.memories = [MemoryPhoto(photo: cover, caption: "PRIVATE_CAPTION")]
        book.pack = [PackItem(title: "PRIVATE_PACK", checked: true)]
        let payer = Person(name: "PRIVATE_NAME")
        book.people = [payer]
        book.expenses = [Expense(title: "PRIVATE_EXPENSE", cents: 19300, payer: payer.id, participants: [payer.id])]
        book.printSplit = true
        book.departureReminder = true
        book.stopReminder = true
        let last = try XCTUnwrap(book.days.last?.date)
        book.days.append(TripDay(date: last.addingTimeInterval(86400)))
        book.days[0].stops.append(Stop(minute: 70, endMinute: 110, title: "A 🚌", place: "Gate B", note: "PRIVATE_NOTE", cents: 19700, transport: .bus))
        book.days[0].stops.append(Stop(title: "自由散步", transport: .walk))
        try book.validate()
        return book
    }

    private func ids(_ book: Trip) -> [UUID] {
        [book.id] + book.days.map(\.id) + book.days.flatMap { $0.stops.map(\.id) }
    }

    private func file(_ package: SharePackage, named name: String) throws -> URL {
        let folder = package.directory
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(package.items.count, 1)
        let item = try XCTUnwrap(package.items.first)
        XCTAssertEqual(item.lastPathComponent, name)
        return item
    }

    @MainActor
    func testReviewedCopyMatchesActualFileWithNoPrivateFieldsCarriedOver() async throws {
        let original = try source()
        let before = original
        let copy = SharedItinerary(original)
        let first = try file(copy.package(), named: "FoldTrip-Itinerary.foldtrip")
        let bytes = try Data(contentsOf: first)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(Set(root.keys), ["version", "trip"])
        XCTAssertEqual(root["version"] as? Int, 1)
        let raw = try XCTUnwrap(root["trip"] as? [String: Any])
        XCTAssertEqual(Set(raw.keys), ["id", "title", "zoneID", "currency", "style", "scene", "days", "pack", "people", "expenses", "printSplit", "memories", "stickers", "departureReminder", "stopReminder"])
        let days = try XCTUnwrap(raw["days"] as? [[String: Any]])
        XCTAssertEqual(days.count, original.days.count)
        for (index, day) in days.enumerated() {
            XCTAssertEqual(Set(day.keys), ["id", "date", "stops"])
            let stops = try XCTUnwrap(day["stops"] as? [[String: Any]])
            XCTAssertEqual(stops.count, original.days[index].stops.count)
            for stop in stops {
                XCTAssertTrue(Set(stop.keys).isSubset(of: ["id", "minute", "endMinute", "title", "place", "note", "cents", "transport"]))
                XCTAssertEqual(stop["note"] as? String, "")
                XCTAssertEqual(stop["cents"] as? Int, 0)
            }
        }
        let decoded = try XCTUnwrap(Archive.decode(bytes).trip)
        XCTAssertEqual(decoded, copy.book)
        guard decoded.days.map({ $0.stops.count }) == original.days.map({ $0.stops.count }) else {
            return XCTFail("Itinerary day or stop count changed")
        }
        var expected = Trip(id: decoded.id, title: original.title, zoneID: original.zoneID, currency: "USD", days: original.days)
        for i in expected.days.indices {
            expected.days[i].id = decoded.days[i].id
            for j in expected.days[i].stops.indices {
                expected.days[i].stops[j].id = decoded.days[i].stops[j].id
                expected.days[i].stops[j].note = ""
                expected.days[i].stops[j].cents = 0
            }
        }
        XCTAssertEqual(decoded, expected)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("PRIVATE_"))
        let second = SharedItinerary(original)
        let newIDs = ids(copy.book) + ids(second.book)
        var privateIDs = Set(ids(original))
        privateIDs.formUnion(original.people.map(\.id))
        privateIDs.formUnion(original.expenses.map(\.id))
        privateIDs.formUnion(original.stickers.map(\.id))
        privateIDs.formUnion(original.memories.map(\.id))
        privateIDs.formUnion(original.pack.map(\.id))
        XCTAssertEqual(Set(newIDs).count, newIDs.count)
        XCTAssertTrue(privateIDs.isDisjoint(with: newIDs))
        let full = try file(SharePackage(fullBook: original), named: "FoldTrip.foldtrip")
        XCTAssertEqual(try Archive.decode(Data(contentsOf: full)).trip, before)
        XCTAssertEqual(try Data(contentsOf: first), bytes)
        XCTAssertEqual(original, before)
    }

    @MainActor
    func testFreeRecipientCanEditReopenAndSendBackWithoutPrivateNotes() async throws {
        guard Launch.isUnitHost, ProcessInfo.processInfo.environment["FOLDTRIP_UNIT_HOST"] == "1" else { throw SetupError.unisolated }
        let repo = Repository(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: repo.root) }
        let store = TripStore(isolatedRepository: repo)
        let original = try source()
        XCTAssertTrue(store.add(original))
        let copy = SharedItinerary(original)
        let first = try file(copy.package(), named: "FoldTrip-Itinerary.foldtrip")
        store.receive(first)
        XCTAssertNil(store.pendingRestore)
        XCTAssertFalse(store.hasPro)
        XCTAssertFalse(store.showPaywall)
        let received = try XCTUnwrap(store.trips.first { $0.id != original.id })
        XCTAssertNotEqual(received.id, copy.id)
        var expected = copy.book
        expected.id = received.id
        XCTAssertEqual(received, expected)
        let binding = try XCTUnwrap(store.trip(received.id))
        binding.wrappedValue.days[0].stops[0].place = "East exit"
        binding.wrappedValue.days[0].stops[0].note = "PRIVATE_REPLY"
        store.flush()
        let reopened = TripStore(isolatedRepository: repo)
        let edited = try XCTUnwrap(reopened.trip(received.id)?.wrappedValue)
        XCTAssertEqual(edited.days[0].stops[0].note, "PRIVATE_REPLY")
        let next = try file(SharedItinerary(edited).package(), named: "FoldTrip-Itinerary.foldtrip")
        let reply = try XCTUnwrap(Archive.decode(Data(contentsOf: next)).trip)
        XCTAssertEqual(reply.days[0].stops[0].note, "")
        XCTAssertEqual(reply.days[0].stops[0].place, "East exit")
        let saved = reopened.library
        reopened.receive(next)
        XCTAssertTrue(reopened.showPaywall)
        XCTAssertEqual(reopened.library, saved)
        XCTAssertEqual(try repo.read(), saved)
        XCTAssertEqual(reopened.trip(original.id)?.wrappedValue, original)
    }

    @MainActor
    func testInvalidItineraryCannotProduceAFullBookInstead() async throws {
        var original = try source()
        original.zoneID = "Invalid/Zone"
        XCTAssertThrowsError(try SharedItinerary(original).package())
    }

    @MainActor
    func testReviewIsFrozenAndFreeTextIsSharedExactlyAsShown() async throws {
        var original = try source()
        original.title = "Kyoto · 4/3"
        original.days[0].stops[0].title = "集合 300円"
        original.days[0].stops[0].place = "北口 2F"
        let review = SharedItinerary(original)
        original.title = "CHANGED_AFTER_REVIEW"
        original.days.removeFirst()
        let url = try file(review.package(), named: "FoldTrip-Itinerary.foldtrip")
        let sent = try XCTUnwrap(Archive.decode(Data(contentsOf: url)).trip)
        XCTAssertEqual(sent, review.book)
        XCTAssertEqual(sent.title, "Kyoto · 4/3")
        XCTAssertEqual(sent.days.first?.stops.first?.title, "集合 300円")
        XCTAssertEqual(sent.days.first?.stops.first?.place, "北口 2F")
        XCTAssertEqual(sent.days.first?.stops.first?.cents, 0)
    }
}
