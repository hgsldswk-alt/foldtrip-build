import SwiftUI
import UIKit
import XCTest
@testable import FoldTrip

final class MediaIsolationTests: XCTestCase {
    private enum SetupError: Error { case requiresFoldTripUnitHost }

    private func repository() throws -> Repository {
        guard ProcessInfo.processInfo.environment["FOLDTRIP_UNIT_HOST"] == "1", Launch.isUnitHost else {
            throw SetupError.requiresFoldTripUnitHost
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return Repository(root: root)
    }

    @MainActor
    private func open(_ repo: Repository, expecting books: [Trip] = []) -> TripStore {
        let store = TripStore(isolatedRepository: repo)
        XCTAssertFalse(store.isDemo)
        XCTAssertFalse(store.hasPro)
        XCTAssertFalse(store.unreadable)
        XCTAssertEqual(store.trips.count, books.count)
        for book in books {
            XCTAssertEqual(store.trip(book.id)?.wrappedValue, book)
        }
        return store
    }

    @MainActor
    private func jpeg(_ name: String) throws -> Data {
        let image = try XCTUnwrap(ArtCatalog.image(named: name), name)
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.92), name)
    }

    @MainActor
    private func originalBook() throws -> Trip {
        var book = Demo.sample(start: Demo.first)
        book.cover = try jpeg("Scene_alpine")
        book.memories = [
            MemoryPhoto(photo: try jpeg("Scene_kyoto"), caption: "京都"),
            MemoryPhoto(photo: try jpeg("Scene_coast"), caption: "海边")
        ]
        return book
    }

    private func images(_ book: Trip) throws -> [Data] {
        [try XCTUnwrap(book.cover)] + book.memories.map(\.photo)
    }

    @MainActor
    private func export(_ expected: Trip, from store: TripStore) throws -> URL {
        let live = try XCTUnwrap(store.trip(expected.id)?.wrappedValue)
        XCTAssertEqual(live, expected)
        let package = try SharePackage(data: Archive(trip: live).encoded(), filename: "FoldTrip.foldtrip")
        let folder = package.directory
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        XCTAssertEqual(package.items.count, 1)
        let file = try XCTUnwrap(package.items.first)
        XCTAssertEqual(file.lastPathComponent, "FoldTrip.foldtrip")
        let bytes = try Data(contentsOf: file)
        let archive = try Archive.decode(bytes)
        XCTAssertNil(archive.library)
        let book = try XCTUnwrap(archive.trip)
        XCTAssertEqual(book.id, expected.id)
        XCTAssertEqual(book.cover, expected.cover)
        XCTAssertEqual(book.memories, expected.memories)
        for data in try images(book) {
            _ = try XCTUnwrap(PhotoThumbnail.decode(data, maxPixels: 160))
        }

        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? NSDictionary)
        let fields = try JSONSerialization.jsonObject(with: JSONEncoder().encode(expected))
        XCTAssertTrue(raw.isEqual(to: ["version": 1, "trip": fields]), "Unexpected single-book payload")
        return file
    }

    @MainActor
    private func receive(_ file: URL, expecting source: Trip, beside resident: Trip, in store: TripStore) throws -> Trip {
        XCTAssertEqual(store.trips, [resident])
        store.receive(file)
        XCTAssertNil(store.pendingRestore)
        XCTAssertFalse(store.showPaywall)
        XCTAssertEqual(store.trips.count, 2)
        XCTAssertEqual(store.trip(resident.id)?.wrappedValue, resident)
        let added = try XCTUnwrap(store.trips.first { $0.id != resident.id })
        XCTAssertNotEqual(added.id, source.id)
        var expected = source
        expected.id = added.id
        expected.departureReminder = false
        expected.stopReminder = false
        XCTAssertEqual(added, expected)
        return expected
    }

    @MainActor
    func testCompanionChangesCoverAndReturnsTheSavedCopyUnderTheSameFilename() async throws {
        let home = try repository()
        let away = try repository()
        let owner = open(home)
        let friend = open(away)
        let original = try originalBook()
        let other = Trip(title: original.title, zoneID: original.zoneID, currency: original.currency,
                         cover: try jpeg("OpenBook"), days: original.days,
                         memories: [MemoryPhoto(photo: try jpeg("Cloth"))])
        let replacement = try jpeg("DeskThumb_alpine")
        XCTAssertEqual(Set(try images(original) + images(other) + [replacement]).count, 6)
        XCTAssertTrue(owner.add(original))
        XCTAssertTrue(friend.add(other))
        let sent = try export(original, from: owner)
        var edited = try receive(sent, expecting: original, beside: other, in: friend)
        let binding = try XCTUnwrap(friend.trip(edited.id))
        binding.wrappedValue.cover = replacement
        friend.flush()
        edited.cover = replacement

        let returned = try export(edited, from: open(away, expecting: [other, edited]))
        XCTAssertEqual(sent.lastPathComponent, returned.lastPathComponent)
        XCTAssertNotEqual(sent, returned)
        XCTAssertEqual(try Archive.decode(Data(contentsOf: sent)).trip, original)
        let copy = try receive(returned, expecting: edited, beside: original, in: owner)
        let reopened = open(home, expecting: [original, copy])
        _ = try export(original, from: reopened)

        reopened.delete(original.id)
        let remaining = open(home, expecting: [copy])
        _ = try export(copy, from: remaining)
        let repeated = try receive(returned, expecting: edited, beside: copy, in: remaining)
        XCTAssertNotEqual(repeated.id, original.id)
        _ = open(home, expecting: [copy, repeated])
    }

    @MainActor
    func testDeletingOriginalPreservesReturnedPhotosWithCollidingIDs() async throws {
        try checkDeletion(keepOriginal: false)
    }

    @MainActor
    func testDeletingReturnPreservesOriginalPhotosWithCollidingIDs() async throws {
        try checkDeletion(keepOriginal: true)
    }

    @MainActor
    private func checkDeletion(keepOriginal: Bool) throws {
        let home = try repository()
        let owner = open(home)
        let sender = open(try repository())
        let original = try originalBook()
        var revision = original
        revision.cover = try jpeg("DeskThumb_alpine")
        revision.memories[0].photo = try jpeg("DeskThumb_kyoto")
        revision.memories[1].photo = try jpeg("DeskThumb_coast")
        XCTAssertEqual(revision.id, original.id)
        XCTAssertEqual(revision.memories.map(\.id), original.memories.map(\.id))
        XCTAssertEqual(Set(try images(original) + images(revision)).count, 6)
        XCTAssertTrue(owner.add(original))
        XCTAssertTrue(sender.add(revision))
        let file = try export(revision, from: sender)
        let copy = try receive(file, expecting: revision, beside: original, in: owner)
        let full = owner.library
        owner.receive(file)
        XCTAssertTrue(owner.showPaywall)
        XCTAssertEqual(owner.library, full)
        let both = open(home, expecting: [original, copy])

        let survivor = keepOriginal ? original : copy
        let deleted = keepOriginal ? copy : original
        both.delete(deleted.id)
        XCTAssertNil(both.trip(deleted.id))
        XCTAssertEqual(both.trips, [survivor])
        let remaining = open(home, expecting: [survivor])
        let saved = try export(survivor, from: remaining)
        let repeated = try receive(file, expecting: revision, beside: survivor, in: remaining)
        XCTAssertNotEqual(repeated.id, deleted.id)
        let reopened = open(home, expecting: [survivor, repeated])
        _ = try export(repeated, from: reopened)
        _ = try receive(saved, expecting: survivor, beside: revision, in: sender)
    }
}
