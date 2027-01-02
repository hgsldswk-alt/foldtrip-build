import SwiftUI
import XCTest
@testable import FoldTrip

final class EditableBookImportTests: XCTestCase {
    @MainActor
    func testUnitHostDoesNotLoadAnApplicationLibrary() async {
        guard ProcessInfo.processInfo.environment["FOLDTRIP_UNIT_HOST"] == "1", Launch.isUnitHost else {
            return XCTFail("The FoldTrip unit scheme must inject its host flag; the bundle fallback alone is insufficient")
        }
        let host = TripStore()
        XCTAssertTrue(host.isDemo)
        XCTAssertEqual(host.library, Library())
        XCTAssertTrue(host.backups.isEmpty)
        XCTAssertFalse(host.hasPro)
    }

    private func share(_ data: Data, as name: String = "FoldTrip.foldtrip") throws -> URL {
        let package = try SharePackage(data: data, filename: name)
        let folder = package.directory
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(package.items.count, 1)
        let file = try XCTUnwrap(package.items.first)
        XCTAssertEqual(file.lastPathComponent, name)
        return file
    }

    @MainActor
    private func withOriginal(_ original: Trip, pro: Bool = false,
                              run: @MainActor (TripStore, Repository) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repo = Repository(root: root)
        let seed = Library(trips: [original], pinnedID: original.id)
        try repo.write(seed)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let store = TripStore(isolatedRepository: repo)
        XCTAssertFalse(store.isDemo)
        XCTAssertFalse(store.hasPro)
        store.setPro(pro)
        XCTAssertEqual(store.hasPro, pro)
        guard store.library == seed else { return XCTFail("Failed to open the seeded library") }
        try run(store, repo)
    }

    @MainActor
    func testReturnedBookIsEditableAndCanBeImportedAgain() async throws {
        try checkRoundTrip(pro: false)
        try checkRoundTrip(pro: true)
    }

    @MainActor
    private func checkRoundTrip(pro: Bool) throws {
        var original = try XCTUnwrap(Demo.library().trips.first)
        original.cover = try XCTUnwrap(original.memories.first?.photo)
        XCTAssertFalse(original.stickers.isEmpty)
        XCTAssertTrue(original.departureReminder && original.stopReminder)
        let bytes = try Archive(trip: original).encoded()
        let file = try share(bytes)

        try withOriginal(original, pro: pro) { store, repo in
            store.receive(file)
            XCTAssertNil(store.pendingRestore)
            XCTAssertEqual(store.trips.count, 2)
            let copy = try XCTUnwrap(store.trips.first { $0.id != original.id })
            var expected = original
            expected.id = copy.id
            expected.departureReminder = false
            expected.stopReminder = false
            XCTAssertEqual(copy, expected)
            XCTAssertFalse(copy.departureReminder)
            XCTAssertFalse(copy.stopReminder)
            XCTAssertEqual(copy.title, original.title)
            XCTAssertEqual(copy.pack, original.pack)
            XCTAssertEqual(copy.cover, original.cover)
            XCTAssertEqual(copy.memories, original.memories)
            XCTAssertEqual(copy.stickers, original.stickers)
            XCTAssertEqual(copy.days, original.days)
            XCTAssertEqual(copy.people, original.people)
            XCTAssertEqual(copy.expenses, original.expenses)
            let balances = try XCTUnwrap(Settlement.balances(original))
            XCTAssertEqual(Settlement.balances(copy), balances)

            let binding = try XCTUnwrap(store.trip(copy.id))
            var edited = binding.wrappedValue
            let day = try XCTUnwrap(edited.days.indices.first)
            let stop = try XCTUnwrap(edited.days[day].stops.indices.first)
            let bill = try XCTUnwrap(edited.expenses.indices.first)
            let guest = Person(name: "Guest")
            edited.people.append(guest)
            edited.expenses[bill].payer = guest.id
            edited.days[day].stops[stop].title = "New meeting point"
            edited.title += " (edited)"
            edited.stopReminder = true
            binding.wrappedValue = edited
            store.flush()

            let saved = try repo.read()
            XCTAssertEqual(saved, store.library)
            XCTAssertEqual(saved.pinnedID, original.id)
            XCTAssertEqual(saved.trips.first { $0.id == original.id }, original)
            let changed = try XCTUnwrap(saved.trips.first { $0.id == copy.id })
            XCTAssertEqual(changed, edited)
            XCTAssertEqual(Settlement.balances(changed)?.last, edited.expenses[bill].cents)
            XCTAssertEqual(Journey.next(changed, now: changed.start)?.stop, edited.days[day].stops[stop])
            let notices = Reminders.plan(saved, now: original.start)
            XCTAssertEqual(notices.count, 2 * Journey.schedule(original).count)
            XCTAssertEqual(Set(notices.map(\.id)).count, notices.count)
            XCTAssertEqual(try Data(contentsOf: file), bytes)

            if !store.hasPro {
                store.receive(file)
                XCTAssertTrue(store.showPaywall)
                XCTAssertEqual(store.library, saved)
                XCTAssertEqual(try repo.read(), saved)
                store.showPaywall = false
                store.delete(copy.id)
            }
            store.receive(file)
            XCTAssertEqual(store.trips.count, store.hasPro ? 3 : 2)
            let next = try XCTUnwrap(store.trips.first { $0.id != original.id && $0.id != copy.id })
            expected.id = next.id
            XCTAssertEqual(next, expected)
            XCTAssertEqual(store.trip(original.id)?.wrappedValue, original)
            if store.hasPro { XCTAssertEqual(store.trip(copy.id)?.wrappedValue, edited) }
            XCTAssertEqual(try repo.read(), store.library)
            XCTAssertEqual(TripStore(isolatedRepository: repo).library, store.library)
        }
    }

    @MainActor
    func testRenamedBookCannotBecomeTheLibraryOrADailyBackup() async throws {
        let original = try XCTUnwrap(Demo.library().trips.first)
        let file = try share(Archive(trip: original).encoded(), as: "library.foldbackup")
        let repo = Repository(root: file.deletingLastPathComponent())
        XCTAssertThrowsError(try repo.read()) { error in
            XCTAssertEqual(error.localizedDescription, TravelIssue.invalid.localizedDescription)
        }
        try repo.snapshot()
        XCTAssertTrue(try repo.backups().isEmpty)
        XCTAssertEqual(try Archive.decode(Data(contentsOf: file)).trip, original)
    }

    @MainActor
    func testBackupAwaitsConfirmationButSingleBookAddsACopy() async throws {
        let demo = Demo.library()
        let original = try XCTUnwrap(demo.trips.last)
        let incoming = try XCTUnwrap(demo.trips.first)
        let backup = Library(trips: [incoming], pinnedID: incoming.id)
        let full = try share(Archive(library: backup).encoded(), as: "FoldTrip.foldbackup")
        let book = try share(Archive(trip: incoming).encoded())
        try withOriginal(original) { store, repo in
            let before = store.library
            store.receive(full)
            XCTAssertEqual(store.pendingRestore, backup)
            XCTAssertEqual(store.library, before)
            XCTAssertEqual(try repo.read(), before)
            store.pendingRestore = nil

            store.receive(book)
            XCTAssertNil(store.pendingRestore)
            XCTAssertEqual(store.trips.count, 2)
            let added = try XCTUnwrap(store.trips.first { $0.id != original.id })
            XCTAssertNotEqual(added.id, incoming.id)
            XCTAssertEqual(added.title, incoming.title)
            XCTAssertEqual(store.library.pinnedID, original.id)
            XCTAssertEqual(try repo.read(), store.library)
        }
    }

    @MainActor
    func testRejectedFilesLeaveOriginalInMemoryAndOnDisk() async throws {
        let original = try XCTUnwrap(Demo.library().trips.first)
        var orphan = original
        let bill = try XCTUnwrap(original.expenses.indices.first)
        orphan.expenses[bill].payer = UUID()
        var repeated = original
        let stop = try XCTUnwrap(original.days.first?.stops.first)
        let otherDay = try XCTUnwrap(original.days.indices.dropFirst().first)
        repeated.days[otherDay].stops.append(stop)
        var damaged = original
        damaged.memories = [MemoryPhoto(photo: Data("broken".utf8))]
        let encoder = JSONEncoder()
        let invalid: [(String, Data)] = try [
            ("Unknown payer with valid participants", encoder.encode(Archive(trip: orphan))),
            ("Same stop in two days", encoder.encode(Archive(trip: repeated))),
            ("Broken photo", encoder.encode(Archive(trip: damaged))),
            ("Mixed payload", encoder.encode(Archive(library: Library(trips: [original]), trip: original))),
            ("Unsupported version", encoder.encode(Archive(version: 2, trip: original))),
            ("Truncated book", Data(Archive(trip: original).encoded().dropLast()))
        ]
        try withOriginal(original) { store, repo in
            let before = store.library
            for (reason, data) in invalid {
                let file = try share(data)
                store.problem = nil
                store.receive(file)
                XCTAssertEqual(store.problem, TravelIssue.invalid.localizedDescription, reason)
                XCTAssertNil(store.pendingRestore, reason)
                XCTAssertEqual(store.library, before, reason)
                XCTAssertEqual(try repo.read(), before, reason)
            }
        }
    }
}
