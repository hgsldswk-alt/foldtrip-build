import Combine
import SwiftUI
import UIKit
import XCTest
@testable import FoldTrip

final class RestoreRequestTests: XCTestCase {
    private enum SetupError: Error { case requiresUnitHost }

    private struct Fixture {
        let repo: Repository
        let store: TripStore
        let first: URL
        let second: URL
        let book: URL
        let original: Library
        let backup: Library
    }

    @MainActor
    private func makeFixture() throws -> Fixture {
        guard ProcessInfo.processInfo.environment["FOLDTRIP_UNIT_HOST"] == "1", Launch.isUnitHost else {
            throw SetupError.requiresUnitHost
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repo = Repository(root: folder.appendingPathComponent("current", isDirectory: true))
        var local = Demo.sample(start: Demo.first)
        local.title = "Kyoto now"
        let original = Library(trips: [local], pinnedID: local.id)
        try repo.write(original)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        var returned = local
        returned.title = "Kyoto returned"
        returned.stopReminder = true
        returned.departureReminder = true
        let backup = Library(trips: [returned], packingLists: [SavedPack(title: "Day trip", items: ["Tickets"])])
        let first = folder.appendingPathComponent("first.foldbackup")
        let second = folder.appendingPathComponent("empty.foldbackup")
        let book = folder.appendingPathComponent("return.foldtrip")
        try Archive(library: backup).encoded().write(to: first)
        try Archive(library: Library()).encoded().write(to: second)
        try Archive(trip: returned).encoded().write(to: book)
        let store = TripStore(isolatedRepository: repo)
        XCTAssertEqual(store.library, original)
        XCTAssertFalse(store.isDemo)
        return Fixture(repo: repo, store: store, first: first, second: second, book: book,
                       original: original, backup: backup)
    }

    @MainActor
    private func check(_ f: Fixture, _ expected: Library, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(f.store.library, expected, file: file, line: line)
        XCTAssertEqual(try f.repo.read(), expected, file: file, line: line)
        XCTAssertEqual(TripStore(isolatedRepository: f.repo).library, expected, file: file, line: line)
    }

    @MainActor
    func testSecondFileCannotReplaceTheBackupOrEnterTheLibraryUntilReopened() async throws {
        let f = try makeFixture()
        let window = UUID()
        f.store.receive(f.first, window: window)
        let first = try XCTUnwrap(f.store.restoreRequest)
        XCTAssertEqual(first.window, window)
        XCTAssertEqual(first.filename, "first.foldbackup")
        XCTAssertFalse(first.skippedFile)
        for file in [f.book, f.second, f.second.appendingPathExtension("missing")] {
            f.store.receive(file, window: UUID())
            XCTAssertEqual(f.store.restoreRequest?.id, first.id)
            XCTAssertEqual(f.store.restoreRequest?.window, window)
            XCTAssertEqual(f.store.pendingRestore, f.backup)
            XCTAssertTrue(f.store.restoreRequest?.skippedFile == true)
            XCTAssertFalse(f.store.showPaywall)
            XCTAssertNil(f.store.problem)
            try check(f, f.original)
        }
        f.store.cancelRestore(first.id)
        XCTAssertNil(f.store.restoreRequest)
        try check(f, f.original)
        f.store.receive(f.book, window: window)
        let copy = try XCTUnwrap(f.store.trips.first)
        XCTAssertNotEqual(copy.id, f.original.trips[0].id)
        XCTAssertEqual(copy.title, f.backup.trips[0].title)
        XCTAssertFalse(copy.stopReminder)
        XCTAssertFalse(copy.departureReminder)
        var expected = f.original
        expected.trips.insert(copy, at: 0)
        try check(f, expected)
    }

    @MainActor
    func testLateCallbacksCannotCancelOrApplyTheNextRequestEvenForIdenticalBackups() async throws {
        let f = try makeFixture()
        let window = UUID()
        f.store.receive(f.first, window: window)
        let first = try XCTUnwrap(f.store.restoreRequest)
        f.store.cancelRestore(first.id)
        f.store.receive(f.first, window: window)
        let next = try XCTUnwrap(f.store.restoreRequest)
        XCTAssertNotEqual(first.id, next.id)
        XCTAssertFalse(f.store.confirmRestore(first.id))
        f.store.cancelRestore(first.id)
        f.store.pendingRestore = nil
        XCTAssertEqual(f.store.restoreRequest?.id, next.id)
        XCTAssertFalse(f.store.canRestore(first))
        XCTAssertTrue(f.store.canRestore(next))
        try check(f, f.original)
        XCTAssertTrue(f.store.confirmRestore(next.id))
        let generation = f.store.restoreGeneration
        XCTAssertFalse(f.store.confirmRestore(next.id))
        XCTAssertEqual(f.store.restoreGeneration, generation)
        try check(f, f.backup)
    }

    @MainActor
    func testConfirmationUsesThePreviewedValueAfterSourceChangeAndRetiresOldBindings() async throws {
        for delete in [false, true] {
            let f = try makeFixture()
            let old = try XCTUnwrap(f.store.trip(f.original.trips[0].id))
            f.store.receive(f.first, window: UUID())
            let request = try XCTUnwrap(f.store.restoreRequest)
            if delete { try FileManager.default.removeItem(at: f.first) }
            else { try Data(contentsOf: f.second).write(to: f.first, options: .atomic) }
            XCTAssertTrue(f.store.confirmRestore(request.id))
            old.wrappedValue.title = "Old draft"
            XCTAssertNil(f.store.restoreRequest)
            try check(f, f.backup)
        }
    }

    @MainActor
    func testPinSettingsListsAndBookChangesEachInvalidateAWaitingRestore() async throws {
        let mutations: [@MainActor (TripStore) -> Void] = [
            { $0.pin(nil) },
            { $0.configure { $0.paper = .letter } },
            { $0.saveList(SavedPack(title: "Trip", items: ["Ticket"])) },
            { $0.delete($0.trips[0].id) },
            { store in XCTAssertTrue(store.add(Demo.sample(start: Demo.first))) }
        ]
        for mutate in mutations {
            let f = try makeFixture()
            let generation = f.store.restoreGeneration
            f.store.receive(f.first, window: UUID())
            let request = try XCTUnwrap(f.store.restoreRequest)
            mutate(f.store)
            let edited = f.store.library
            XCTAssertNotEqual(edited, f.original)
            XCTAssertFalse(f.store.canRestore(request))
            XCTAssertFalse(f.store.confirmRestore(request.id))
            XCTAssertNil(f.store.restoreRequest)
            XCTAssertEqual(f.store.restoreGeneration, generation)
            XCTAssertEqual(f.store.problem, tr("旅册或设置已更改。请重新选择备份。"))
            try check(f, edited)
        }
    }

    @MainActor
    func testLatePhotoMakesConfirmationStaleAndAutosaveStillRuns() async throws {
        let f = try makeFixture()
        let target = f.store.target(for: f.original.trips[0].id)
        let data = try XCTUnwrap(ArtCatalog.image(named: "Scene_alpine")?.jpegData(compressionQuality: 0.75))
        await f.store.importMemories([data], to: target) { photo in
            f.store.receive(f.first, window: UUID())
            return photo
        }
        let request = try XCTUnwrap(f.store.restoreRequest)
        let edited = f.store.library
        XCTAssertEqual(edited.trips.first?.memories.last?.photo, data)
        let saved = XCTestExpectation(description: "Pending photo save did not get cancelled")
        let observation = f.store.$library.dropFirst().first { $0 == edited }.sink { _ in saved.fulfill() }
        defer { observation.cancel() }
        XCTAssertFalse(f.store.confirmRestore(request.id))
        let result = await XCTWaiter.fulfillment(of: [saved], timeout: 3)
        XCTAssertEqual(result, .completed)
        try check(f, edited)
    }

    @MainActor
    func testFullShelfSkipsPaywallUntilReopenAndBackupRemainsFree() async throws {
        for pro in [false, true] {
            let f = try makeFixture()
            XCTAssertTrue(f.store.add(Demo.sample(start: Demo.first)))
            f.store.setPro(pro)
            f.store.receive(f.first, window: UUID())
            let id = try XCTUnwrap(f.store.restoreRequest?.id)
            f.store.receive(f.book, window: UUID())
            XCTAssertFalse(f.store.showPaywall)
            XCTAssertEqual(f.store.trips.count, 2)
            f.store.cancelRestore(id)
            f.store.receive(f.book, window: UUID())
            XCTAssertEqual(f.store.showPaywall, !pro)
            XCTAssertEqual(f.store.trips.count, pro ? 3 : 2)
            f.store.showPaywall = false
            f.store.problem = nil
            f.store.receive(f.second, window: UUID())
            let empty = try XCTUnwrap(f.store.restoreRequest)
            XCTAssertTrue(empty.backup.trips.isEmpty)
            XCTAssertTrue(f.store.confirmRestore(empty.id))
            XCTAssertEqual(f.store.hasPro, pro)
            try check(f, Library())
        }
    }

    @MainActor
    func testOtherWindowGetsItsOwnReminderButCannotDismissTheFirstBackup() async throws {
        let f = try makeFixture()
        let a = UUID(), b = UUID(), c = UUID()
        f.store.receive(f.first, window: a)
        let first = try XCTUnwrap(f.store.restoreRequest)
        f.store.receive(f.book, window: b)
        f.store.receive(f.second, window: c)
        XCTAssertEqual(f.store.skippedWindows, Set([b, c]))
        f.store.dismissSkippedFile(in: b)
        f.store.closeRestoreWindow(c)
        XCTAssertTrue(f.store.skippedWindows.isEmpty)
        XCTAssertEqual(f.store.restoreRequest?.id, first.id)
        f.store.receive(f.book, window: b)
        f.store.closeRestoreWindow(a)
        XCTAssertNil(f.store.restoreRequest)
        XCTAssertFalse(f.store.confirmRestore(first.id))
        XCTAssertTrue(f.store.skippedWindows.contains(b))
        try check(f, f.original)
        f.store.receive(f.second, window: b)
        XCTAssertEqual(f.store.restoreRequest?.window, b)
        XCTAssertTrue(f.store.skippedWindows.isEmpty)
    }

    @MainActor
    func testModelOnlyCompatibilityAcceptsExactlyThePendingBackup() async throws {
        let f = try makeFixture()
        f.store.receive(f.first)
        let queued = try XCTUnwrap(f.store.pendingRestore)
        f.store.restore(Library())
        XCTAssertEqual(f.store.pendingRestore, queued)
        try check(f, f.original)
        f.store.restore(queued)
        XCTAssertNil(f.store.restoreRequest)
        try check(f, f.backup)
    }

    @MainActor
    func testOldDeleteAndTemplateActionsCannotChangeAReplacementWithTheSameIDs() async throws {
        let f = try makeFixture()
        let old = f.store.target(for: f.original.trips[0].id)
        let generation = f.store.restoreGeneration
        let list = try XCTUnwrap(f.backup.packingLists.first)
        f.store.saveList(list, generation: generation)
        f.store.receive(f.first, window: UUID())
        let request = try XCTUnwrap(f.store.restoreRequest)
        XCTAssertTrue(f.store.confirmRestore(request.id))
        f.store.delete(old)
        f.store.removeList(list.id, generation: generation)
        f.store.saveList(SavedPack(title: "Stale", items: ["Old"]), generation: generation)
        try check(f, f.backup)
        f.store.removeList(list.id, generation: f.store.restoreGeneration)
        XCTAssertTrue(f.store.library.packingLists.isEmpty)
        f.store.delete(f.store.target(for: old.id))
        try check(f, Library())
    }

    @MainActor
    func testFailedWriteDoesNotRetireCurrentEditorsOrRetryAnOldConfirmation() async throws {
        let f = try makeFixture()
        let generation = f.store.restoreGeneration
        let old = try XCTUnwrap(f.store.trip(f.original.trips[0].id))
        f.store.receive(f.first, window: UUID())
        let request = try XCTUnwrap(f.store.restoreRequest)
        let held = f.repo.root.deletingLastPathComponent().appendingPathComponent("held", isDirectory: true)
        try FileManager.default.moveItem(at: f.repo.root, to: held)
        let obstruction = f.repo.root.deletingLastPathComponent().appendingPathComponent("current")
        try Data([1]).write(to: obstruction)
        XCTAssertFalse(f.store.confirmRestore(request.id))
        XCTAssertEqual(f.store.restoreGeneration, generation)
        XCTAssertNil(f.store.restoreRequest)
        XCTAssertEqual(f.store.problem, TravelIssue.save.localizedDescription)
        XCTAssertEqual(try Data(contentsOf: obstruction), Data([1]))
        try FileManager.default.removeItem(at: obstruction)
        try FileManager.default.moveItem(at: held, to: f.repo.root)
        XCTAssertFalse(f.store.confirmRestore(request.id))
        try check(f, f.original)
        old.wrappedValue.title = "Still editable"
        XCTAssertEqual(f.store.trips.first?.title, "Still editable")
        let saved = XCTestExpectation(description: "The original editor still autosaves after a failed restore")
        let expected = f.store.library
        let observation = f.store.$library.dropFirst().first { $0 == expected }.sink { _ in saved.fulfill() }
        defer { observation.cancel() }
        let result = await XCTWaiter.fulfillment(of: [saved], timeout: 3)
        XCTAssertEqual(result, .completed)
        try check(f, expected)
    }
}
