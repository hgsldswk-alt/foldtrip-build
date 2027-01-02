import SwiftUI
import XCTest
@testable import FoldTrip

final class HeavyDayOrderTests: XCTestCase {
    private enum SetupError: Error { case unisolated }

    @MainActor
    private func fixture() throws -> (Repository, TripStore, Trip, Trip) {
        guard Launch.isUnitHost, ProcessInfo.processInfo.environment["FOLDTRIP_UNIT_HOST"] == "1" else {
            throw SetupError.unisolated
        }
        let repo = Repository(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let store = TripStore(isolatedRepository: repo)
        addTeardownBlock { try FileManager.default.removeItem(at: repo.root) }
        var trip = Demo.sample(start: Demo.first)
        let peer = Demo.sample(start: Demo.first)
        XCTAssertEqual(trip.title, peer.title)
        XCTAssertNotEqual(trip.id, peer.id)
        let tail = (1...57).map { String(format: "line-%02d", $0) }.joined(separator: "\n")
        for n in 4...36 {
            trip.days[2].stops.append(Stop(minute: 960 + 5 * n, title: String(format: "%02d", n),
                                           note: n == 36 ? tail : "", transport: .train))
        }
        XCTAssertEqual(trip.days.map { $0.stops.count }, [4, 4, 36])
        XCTAssertEqual(Set(trip.days.flatMap { $0.stops.map(\.id) }).count, 44)
        XCTAssertTrue(store.add(trip))
        XCTAssertTrue(store.add(peer))
        store.pin(trip.id, generation: store.restoreGeneration)
        XCTAssertEqual(try repo.read(), Library(trips: [peer, trip], pinnedID: trip.id))
        return (repo, store, trip, peer)
    }

    @MainActor
    private func reopen(_ repo: Repository, expecting expected: Library) throws -> TripStore {
        XCTAssertEqual(try repo.read(), expected)
        let reopened = TripStore(isolatedRepository: repo)
        XCTAssertFalse(reopened.unreadable)
        XCTAssertNil(reopened.problem)
        XCTAssertEqual(reopened.library, expected)
        return reopened
    }

    @MainActor
    func testThirtySixMovesAcrossReopensKeepEveryRowAndPinnedBookIndependentOfShelfPosition() async throws {
        let (repo, initial, trip, peer) = try fixture()
        var store = initial
        let rows = trip.days[2].stops
        let times = Journey.schedule(trip).map(\.date)
        XCTAssertEqual(times.count, 44)
        for turn in 1...36 {
            let binding = try XCTUnwrap(store.trip(trip.id))
            binding.wrappedValue.days[2].stops.move(fromOffsets: IndexSet(integer: 35), toOffset: 0)
            var expected = trip
            expected.days[2].stops = Array(rows.suffix(turn)) + Array(rows.dropLast(turn))
            XCTAssertEqual(binding.wrappedValue, expected, "turn \(turn)")
            XCTAssertEqual(Journey.schedule(binding.wrappedValue).map(\.date), times)
            XCTAssertEqual(store.trip(peer.id)?.wrappedValue, peer)
            if turn == 1 || turn == 18 || turn == 36 {
                let promoteTrip = turn == 18
                store.promote(promoteTrip ? trip.id : peer.id)
                let books = promoteTrip ? [expected, peer] : [peer, expected]
                store = try reopen(repo, expecting: Library(trips: books, pinnedID: trip.id))
            }
        }
        XCTAssertEqual(store.trip(trip.id)?.wrappedValue, trip)
    }

    @MainActor
    func testInverseMoveAfterReopenOnlyReversesDayThreeWhileDayTwoAndPinChangeSurvive() async throws {
        let (repo, initial, trip, peer) = try fixture()
        let binding = try XCTUnwrap(initial.trip(trip.id))
        let day = trip.days[2]
        let edit = TripStore.StopEdit(target: initial.target(for: trip.id), day: day,
                                      currency: trip.currency, existing: day.stops[35])
        binding.wrappedValue.days[2].stops.move(fromOffsets: IndexSet(integer: 35), toOffset: 0)
        binding.wrappedValue.days[1].stops.move(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        var revised = edit.stop
        revised.place = "South exit"
        XCTAssertTrue(initial.saveStop(revised, edit: edit))
        initial.pin(peer.id, generation: initial.restoreGeneration)
        var expected = trip
        expected.days[1].stops = Array(trip.days[1].stops.dropFirst()) + [trip.days[1].stops[0]]
        expected.days[2].stops = [revised] + Array(day.stops.dropLast())
        let next = try reopen(repo, expecting: Library(trips: [peer, expected], pinnedID: peer.id))
        let fresh = try XCTUnwrap(next.trip(trip.id))
        fresh.wrappedValue.days[2].stops.move(fromOffsets: IndexSet(integer: 0), toOffset: 36)
        next.flush()
        expected.days[2].stops = Array(day.stops.dropLast()) + [revised]
        let last = try reopen(repo, expecting: Library(trips: [peer, expected], pinnedID: peer.id))
        XCTAssertEqual(last.trips[1].days[2].stops.last?.note.split(separator: "\n").count, 57)
        XCTAssertEqual(last.trips[1].days[2].stops.map(\.id), day.stops.map(\.id))
    }

    @MainActor
    func testShiftingTravelDatesAndBackKeepsHeavyOrderAndRejectsOldDayWhileShifted() async throws {
        let (repo, store, trip, peer) = try fixture()
        let target = store.target(for: trip.id)
        let binding = try XCTUnwrap(store.trip(trip.id))
        let last = trip.days[2].stops[35]
        let draft = TripStore.StopEdit(target: target, day: trip.days[2], currency: trip.currency, existing: last)
        binding.wrappedValue.days[2].stops.move(fromOffsets: IndexSet(integer: 35), toOffset: 1)
        var reordered = trip
        let moved = reordered.days[2].stops.removeLast()
        reordered.days[2].stops.insert(moved, at: 1)
        var shifted = trip
        for i in trip.days.indices {
            shifted.days[i].date = try XCTUnwrap(trip.calendar.date(byAdding: .day, value: 1, to: trip.days[i].date))
        }
        XCTAssertTrue(store.saveForm(shifted, original: trip, to: target))
        var stale = last
        stale.title = "Wrong date"
        XCTAssertFalse(store.saveStop(stale, edit: draft))
        shifted.days[2].stops = reordered.days[2].stops
        store.flush()
        let next = try reopen(repo, expecting: Library(trips: [peer, shifted], pinnedID: trip.id))
        XCTAssertTrue(next.saveForm(reordered, original: shifted, to: next.target(for: trip.id)))
        next.flush()
        _ = try reopen(repo, expecting: Library(trips: [peer, reordered], pinnedID: trip.id))
    }
}
