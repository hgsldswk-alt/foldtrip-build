import Combine
import SwiftUI
import UIKit
import XCTest
@testable import FoldTrip

final class LatePhotoTests: XCTestCase {
    private enum SetupError: Error { case requiresUnitHost }

    private func book(_ title: String = "A") -> Trip {
        Trip(title: title, zoneID: "UTC", currency: "USD",
             days: [TripDay(date: Date(timeIntervalSince1970: 1_704_067_200))])
    }

    @MainActor
    private func swatch(_ color: UIColor) -> Data {
        let rect = CGRect(x: 0, y: 0, width: 2, height: 2)
        return UIGraphicsImageRenderer(size: rect.size).pngData { context in
            color.setFill()
            context.fill(rect)
        }
    }

    @MainActor
    private func open(_ books: [Trip]) throws -> (TripStore, Repository) {
        guard ProcessInfo.processInfo.environment["FOLDTRIP_UNIT_HOST"] == "1", Launch.isUnitHost else {
            throw SetupError.requiresUnitHost
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let repo = Repository(root: root)
        try repo.write(Library(trips: books))
        let store = TripStore(isolatedRepository: repo)
        XCTAssertEqual(store.trips, books)
        return (store, repo)
    }

    @MainActor
    private func check(_ store: TripStore, _ repo: Repository, _ books: [Trip],
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let expected = Library(trips: books)
        XCTAssertEqual(store.library, expected, file: file, line: line)
        store.flush()
        XCTAssertEqual(try repo.read(), expected, file: file, line: line)
        XCTAssertEqual(TripStore(isolatedRepository: repo).library, expected, file: file, line: line)
    }

    @MainActor
    private func checkAutosave(_ store: TripStore, _ repo: Repository, _ books: [Trip],
                               file: StaticString = #filePath, line: UInt = #line) async throws {
        let expected = Library(trips: books)
        XCTAssertEqual(store.library, expected, file: file, line: line)
        let saved = XCTestExpectation(description: "Autosave committed the edited library")
        let observation = store.$library.dropFirst().first { $0 == expected }.sink { _ in saved.fulfill() }
        defer { observation.cancel() }
        let result = await XCTWaiter.fulfillment(of: [saved], timeout: 3)
        XCTAssertEqual(result, .completed, file: file, line: line)
        XCTAssertEqual(try repo.read(), expected, file: file, line: line)
        XCTAssertEqual(TripStore(isolatedRepository: repo).library, expected, file: file, line: line)
    }

    @MainActor
    func testSameIDRestoreDuringLastLoadInvalidatesWholeBatchAndOldFormOnly() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let old = store.target(for: original.id)
        var restored = original
        restored.title = "Restored"
        restored.memories = [MemoryPhoto(photo: swatch(.blue))]
        let backup = Library(trips: [restored])
        let red = swatch(.red)
        await store.importMemories([0, 1], to: old) { index in
            if index == 0 { return red }
            return await withCheckedContinuation { completion in
                Task { @MainActor in
                    store.restore(backup)
                    completion.resume(returning: red)
                }
            }
        }
        var stale = original
        stale.title = "Stale"
        stale.cover = red
        XCTAssertFalse(store.saveForm(stale, original: original, to: old))
        try check(store, repo, [restored])

        let fresh = store.target(for: restored.id)
        var edited = restored
        edited.title = "Current"
        XCTAssertTrue(store.saveForm(edited, original: restored, to: fresh))
        await store.importMemories([red], to: fresh) { $0 }
        let added = try XCTUnwrap(store.trips.first?.memories.last)
        XCTAssertEqual(added.photo, red)
        edited.memories.append(added)
        try check(store, repo, [edited])
    }

    @MainActor
    func testIdenticalRestoreBeforeTaskStartsAlsoRetiresOldBinding() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let old = store.target(for: original.id)
        let binding = try XCTUnwrap(store.trip(original.id))
        store.restore(store.library)
        binding.wrappedValue.title = "Expired"
        await store.importMemories([swatch(.red)], to: old) { data in
            XCTFail("An expired selection should not start loading")
            return data
        }
        try check(store, repo, [original])

        let current = try XCTUnwrap(store.trip(original.id))
        var edited = original
        edited.title = "Current"
        current.wrappedValue = edited
        try check(store, repo, [edited])
    }

    @MainActor
    func testDeletionAndDifferentIDRestoreNeverRedirectToRemainingBook() async throws {
        let original = book()
        let other = book()
        let red = swatch(.red)
        for restore in [false, true] {
            let (store, repo) = try open([original, other])
            let target = store.target(for: original.id)
            await store.importMemories([0, 1], to: target) { index in
                if index == 0 { return red }
                if restore { store.restore(Library(trips: [other])) }
                else { store.delete(original.id) }
                throw TravelIssue.photo
            }
            XCTAssertNil(store.problem)
            var wrong = other
            wrong.title = "Wrong target"
            XCTAssertFalse(store.saveForm(original, original: original, to: target))
            XCTAssertFalse(store.saveForm(wrong, original: original, to: target))
            try check(store, repo, [other])
        }
    }

    @MainActor
    func testCancelledAndFailedRestoreKeepPendingSelectionValid() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let target = store.target(for: original.id)
        let red = swatch(.red)
        await store.importMemories([red], to: target) { data in
            store.pendingRestore = Library()
            store.pendingRestore = nil
            var invalid = original
            invalid.days = []
            store.restore(Library(trips: [invalid]))
            return data
        }
        XCTAssertEqual(store.problem, TravelIssue.invalid.localizedDescription)
        var expected = original
        let added = try XCTUnwrap(store.trips.first?.memories.first)
        XCTAssertEqual(added.photo, red)
        expected.memories = [added]
        try check(store, repo, [expected])
    }

    @MainActor
    func testFormSavedDuringLoadAndReorderKeepSuccessfulItemsInSelectionOrder() async throws {
        let original = book()
        let other = book("B")
        let (store, repo) = try open([original, other])
        let target = store.target(for: original.id)
        var edited = original
        edited.title = "Renamed"
        let red = swatch(.red), blue = swatch(.blue)
        await store.importMemories([0, 1, 2], to: target) { index in
            if index == 0 { return red }
            if index == 1 { throw TravelIssue.photo }
            store.promote(other.id)
            XCTAssertTrue(store.saveForm(edited, original: original, to: target))
            return blue
        }
        XCTAssertEqual(store.problem, TravelIssue.photo.localizedDescription)
        edited.memories = try XCTUnwrap(store.trip(original.id)?.wrappedValue.memories)
        XCTAssertEqual(edited.memories.map(\.photo), [red, blue])
        try check(store, repo, [other, edited])
    }

    @MainActor
    func testFormSavedAfterAppendRebasesLiveDaysAndPreservesNewContent() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let target = store.target(for: original.id)
        var draft = original
        draft.title = "Renamed"
        draft.style = .kraft
        draft.scene = .coast
        draft.cover = swatch(.blue)
        draft.currency = "JPY"
        draft.zoneID = "Asia/Tokyo"
        draft.days[0].date = draft.calendar.startOfDay(for: original.start.addingTimeInterval(86_400))

        let red = swatch(.red)
        await store.importMemories([red], to: target) { $0 }
        let binding = try XCTUnwrap(store.trip(original.id))
        var live = binding.wrappedValue
        XCTAssertEqual(live.memories.map(\.photo), [red])
        live.days[0].stops = [Stop(title: "New stop")]
        live.days.append(TripDay(date: original.start.addingTimeInterval(3 * 86_400)))
        live.pack = [PackItem(title: "Hat")]
        live.stopReminder = true
        binding.wrappedValue = live
        XCTAssertTrue(store.saveForm(draft, original: original, to: target))

        var expected = draft
        expected.days[0].stops = live.days[0].stops
        expected.days.append(TripDay(id: live.days[1].id, date: draft.start.addingTimeInterval(3 * 86_400)))
        expected.memories = live.memories
        expected.pack = live.pack
        expected.stopReminder = true
        try check(store, repo, [expected])
    }

    @MainActor
    func testTitleEditPreservesReplacedCoverAndDoesNotResurrectDeletedPhoto() async throws {
        var original = book()
        original.memories = [MemoryPhoto(photo: swatch(.blue))]
        let other = book("B")
        let (store, repo) = try open([original, other])
        let target = store.target(for: original.id)
        var draft = original
        draft.title = "Renamed"
        var live = original
        live.memories = []
        live.cover = swatch(.red)
        live.style = .kraft
        let binding = try XCTUnwrap(store.trip(original.id))
        binding.wrappedValue = live
        XCTAssertFalse(store.saveForm(draft, original: original, to: store.target(for: other.id)))
        try check(store, repo, [live, other])
        XCTAssertTrue(store.saveForm(draft, original: original, to: target))
        live.title = draft.title
        try check(store, repo, [live, other])
    }

    @MainActor
    func testCancelledTaskCannotCommitEvenIfLoaderReturnsData() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let target = store.target(for: original.id)
        let red = swatch(.red)
        let task = Task { @MainActor in
            await store.importMemories([0, 1], to: target) { index in
                if index == 1 { withUnsafeCurrentTask { $0?.cancel() } }
                return red
            }
        }
        await task.value
        XCTAssertTrue(task.isCancelled)
        XCTAssertNil(store.problem)
        try check(store, repo, [original])
    }

    @MainActor
    func testSameGenerationConflictingFormsKeepFirstCoverAndRejectWholeSecondEdit() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let target = store.target(for: original.id)
        var first = original, second = original
        first.cover = swatch(.red)
        second.cover = swatch(.blue)
        second.title = "Must not leak"

        XCTAssertTrue(store.saveForm(first, original: original, to: target))
        XCTAssertFalse(store.saveForm(second, original: original, to: target))
        try await checkAutosave(store, repo, [first])
    }

    @MainActor
    func testSameGenerationSceneEditConflictsWithPhotoEdit() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let target = store.target(for: original.id)
        var first = original, second = original
        first.scene = try XCTUnwrap(SceneArt.allCases.first { $0 != original.scene })
        second.cover = swatch(.blue)

        XCTAssertTrue(store.saveForm(first, original: original, to: target))
        XCTAssertFalse(store.saveForm(second, original: original, to: target))
        try await checkAutosave(store, repo, [first])
    }

    @MainActor
    func testSameGenerationFormsCanSaveSameCoverAndMergeTitle() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let target = store.target(for: original.id)
        var first = original, second = original
        first.cover = swatch(.red)
        second.cover = first.cover
        second.title = "Renamed"

        XCTAssertTrue(store.saveForm(first, original: original, to: target))
        XCTAssertTrue(store.saveForm(second, original: original, to: target))
        try await checkAutosave(store, repo, [second])
    }

    @MainActor
    func testCoverAndPhotoAppendAutosaveIndependently() async throws {
        let original = book()
        let (store, repo) = try open([original])
        let target = store.target(for: original.id)
        var edited = original
        edited.cover = swatch(.blue)
        XCTAssertTrue(store.saveForm(edited, original: original, to: target))
        try await checkAutosave(store, repo, [edited])

        let red = swatch(.red)
        await store.importMemories([red], to: target) { $0 }
        let added = try XCTUnwrap(store.trips.first?.memories.first)
        XCTAssertEqual(added.photo, red)
        edited.memories = [added]
        try await checkAutosave(store, repo, [edited])
    }
}
