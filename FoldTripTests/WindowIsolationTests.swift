import Combine
import SwiftUI
import XCTest
@testable import FoldTrip

final class WindowIsolationTests: XCTestCase {
    private enum SetupError: Error { case unisolated }

    @MainActor
    private func fixture() throws -> (TripStore, Repository, Trip, URL) {
        guard Launch.isUnitHost, ProcessInfo.processInfo.environment["FOLDTRIP_UNIT_HOST"] == "1" else {
            throw SetupError.unisolated
        }
        let repo = Repository(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let book = Demo.sample(start: Demo.first)
        try repo.write(Library(trips: [book]))
        addTeardownBlock { try FileManager.default.removeItem(at: repo.root) }
        var returned = book
        returned.title = "Same ID, new shelf"
        let url = repo.root.appendingPathComponent("review.foldbackup")
        try Archive(library: Library(trips: [returned])).encoded().write(to: url)
        return (TripStore(isolatedRepository: repo), repo, book, url)
    }

    @MainActor
    func testUndoBeforeAutosaveDoesNotReviveAnExpiredRestore() async throws {
        let (store, repo, book, url) = try fixture()
        let binding = try XCTUnwrap(store.trip(book.id))
        store.receive(url, window: UUID())
        let first = try XCTUnwrap(store.restoreRequest)
        binding.wrappedValue.title = "Other window"
        XCTAssertFalse(store.canRestore(first))
        binding.wrappedValue.title = book.title
        XCTAssertEqual(store.library, first.baseline)
        XCTAssertFalse(store.canRestore(first))
        XCTAssertFalse(store.confirmRestore(first.id))
        XCTAssertEqual(try repo.read(), first.baseline)
        store.receive(url, window: UUID())
        let next = try XCTUnwrap(store.restoreRequest)
        XCTAssertNotEqual(next.id, first.id)
        XCTAssertTrue(store.confirmRestore(next.id))
        XCTAssertEqual(try repo.read(), first.backup)
    }

    @MainActor
    func testAutosavingTheReviewedValueDoesNotExpireConfirmation() async throws {
        let (store, repo, book, url) = try fixture()
        let binding = try XCTUnwrap(store.trip(book.id))
        binding.wrappedValue.title = "Changed before review"
        store.receive(url, window: UUID())
        let request = try XCTUnwrap(store.restoreRequest)
        let saved = XCTestExpectation(description: "Existing edit saved after opening the card")
        let token = store.$library.dropFirst().first { $0 == request.baseline }.sink { _ in saved.fulfill() }
        defer { token.cancel() }
        let result = await XCTWaiter.fulfillment(of: [saved], timeout: 4)
        XCTAssertEqual(result, .completed)
        XCTAssertEqual(try repo.read(), request.baseline)
        XCTAssertTrue(store.canRestore(request))
        XCTAssertTrue(store.confirmRestore(request.id))
        XCTAssertEqual(try repo.read(), request.backup)
    }

    @MainActor
    func testStaleSettingsAndEditorsCannotWriteToSameIDReplacement() async throws {
        let (store, repo, book, url) = try fixture()
        let generation = store.restoreGeneration
        let target = store.target(for: book.id)
        let day = book.days[0]
        let edit = TripStore.StopEdit(target: target, day: day, currency: book.currency, existing: day.stops[0])
        store.receive(url, window: UUID())
        let request = try XCTUnwrap(store.restoreRequest)
        XCTAssertTrue(store.confirmRestore(request.id))
        store.pin(book.id, generation: generation)
        store.configure(generation: generation) { $0.paper = .letter }
        var changed = edit.stop
        changed.note = "Stale"
        XCTAssertFalse(store.saveStop(changed, edit: edit))
        XCTAssertNil(store.removeDay(day, from: target))
        XCTAssertEqual(store.library, request.backup)
        XCTAssertEqual(try repo.read(), request.backup)
        store.pin(book.id, generation: store.restoreGeneration)
        store.configure(generation: store.restoreGeneration) { $0.paper = .letter }
        let reopened = try repo.read()
        XCTAssertEqual(reopened.settings.paper, .letter)
        XCTAssertEqual(reopened.pinnedID, book.id)
    }

    @MainActor
    func testDeletedPinDoesNotPoisonNextAutosaveOrItineraryCopy() async throws {
        let (store, repo, book, _) = try fixture()
        let second = Demo.sample(start: Demo.first)
        XCTAssertTrue(store.add(second))
        let generation = store.restoreGeneration
        store.delete(store.target(for: second.id))
        store.pin(second.id, generation: generation)
        XCTAssertNil(store.library.pinnedID)
        XCTAssertNil(store.problem)
        let day = book.days[0]
        let edit = TripStore.StopEdit(target: store.target(for: book.id), day: day, currency: book.currency, existing: day.stops[0])
        let review = SharedItinerary(book)
        var update = edit.stop
        update.minute = 525
        update.note = "PRIVATE_NEW"
        XCTAssertTrue(store.saveStop(update, edit: edit))
        let expected = store.library
        let saved = XCTestExpectation(description: "Wait for the edit, not a forced flush")
        let token = store.$library.dropFirst().first { $0 == expected }.sink { _ in saved.fulfill() }
        defer { token.cancel() }
        let result = await XCTWaiter.fulfillment(of: [saved], timeout: 4)
        XCTAssertEqual(result, .completed)
        let reopened = try XCTUnwrap(try repo.read().trips.first)
        XCTAssertEqual(reopened.days[0].stops[0], update)
        for (copy, minute) in [(review, 510), (SharedItinerary(reopened), 525)] {
            let package = try copy.package()
            defer { try? FileManager.default.removeItem(at: package.directory) }
            let file = try XCTUnwrap(package.items.first)
            let sent = try XCTUnwrap(Archive.decode(Data(contentsOf: file)).trip)
            XCTAssertEqual(sent, copy.book)
            XCTAssertNotEqual(sent.id, book.id)
            XCTAssertEqual(sent.days[0].stops[0].minute, minute)
            XCTAssertEqual(sent.days[0].stops[0].note, "")
        }
    }

    @MainActor
    func testDeletedDayDoesNotRedirectOldDeleteEditOrInsertToFirstDay() async throws {
        let (store, repo, book, _) = try fixture()
        let target = store.target(for: book.id)
        let day = book.days[1]
        let edit = TripStore.StopEdit(target: target, day: day, currency: book.currency, existing: day.stops[0])
        let insert = TripStore.StopEdit(target: target, day: day, currency: book.currency)
        XCTAssertEqual(store.removeDay(day, from: target), book.days[2].id)
        XCTAssertNil(store.removeDay(day, from: target))
        XCTAssertFalse(store.saveStop(edit.stop, edit: edit))
        var added = insert.stop
        added.title = "No redirect"
        XCTAssertFalse(store.saveStop(added, edit: insert))
        var expected = book
        expected.days.remove(at: 1)
        XCTAssertEqual(store.trips, [expected])
        store.flush()
        XCTAssertEqual(try repo.read().trips, [expected])
    }

    @MainActor
    func testStaleStopCannotRecreateDeletedRowOrOverwriteAnotherWindow() async throws {
        let (store, repo, book, _) = try fixture()
        let binding = try XCTUnwrap(store.trip(book.id))
        let target = store.target(for: book.id)
        let day = book.days[0]
        let edit = TripStore.StopEdit(target: target, day: day, currency: book.currency, existing: day.stops[0])
        binding.wrappedValue.days[0].stops.swapAt(0, 1)
        var changed = edit.stop
        changed.minute = 525
        XCTAssertTrue(store.saveStop(changed, edit: edit))
        XCTAssertFalse(store.saveStop(edit.stop, edit: edit))
        XCTAssertEqual(store.trips[0].days[0].stops[1], changed)
        XCTAssertNil(store.removeDay(day, from: target))
        let current = TripStore.StopEdit(target: target, day: day, currency: book.currency, existing: changed)
        binding.wrappedValue.days[0].stops.remove(at: 1)
        XCTAssertFalse(store.saveStop(changed, edit: current))
        let add = TripStore.StopEdit(target: target, day: day, currency: book.currency)
        var stop = add.stop
        stop.title = "Only once"
        XCTAssertTrue(store.saveStop(stop, edit: add))
        XCTAssertFalse(store.saveStop(stop, edit: add))
        store.flush()
        let saved = try repo.read().trips[0].days[0]
        XCTAssertEqual(saved.stops, Array(day.stops.dropFirst()) + [stop])
    }
}
