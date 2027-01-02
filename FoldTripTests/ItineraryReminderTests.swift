import SwiftUI
import XCTest
@testable import FoldTrip

final class ItineraryReminderTests: XCTestCase {
    private func utc(_ value: String) throws -> Date {
        try XCTUnwrap(ISO8601DateFormatter().date(from: value), value)
    }

    func testReschedulingAcrossTheFallClockChangeMovesTriggersButKeepsTheirIDs() throws {
        let now = try utc("2027-11-01T00:00:00Z")
        var trip = Trip(title: "夜车", zoneID: "Asia/Tokyo", days: [
            TripDay(date: try utc("2027-11-03T15:00:00Z"), stops: [Stop(minute: 5, title: "上车")]),
            TripDay(date: try utc("2027-11-04T15:00:00Z"), stops: [Stop(minute: 540, title: "集合")])
        ], departureReminder: true, stopReminder: true)
        let original = Reminders.plan(Library(trips: [trip]), now: now)
        XCTAssertEqual(original.map(\.date), try [
            utc("2027-11-03T11:00:00Z"), utc("2027-11-03T14:55:00Z"), utc("2027-11-04T23:50:00Z")
        ])

        let destination = Journey.calendar("America/Los_Angeles")
        trip.days = Journey.rebased(trip.days, from: trip.calendar,
                                    start: try utc("2027-11-07T07:00:00Z"), to: destination)
        trip.zoneID = destination.timeZone.identifier
        let moved = Reminders.plan(Library(trips: [trip]), now: now)
        XCTAssertEqual(moved.map(\.id), original.map(\.id))
        XCTAssertEqual(moved.map(\.date), try [
            utc("2027-11-07T03:00:00Z"), utc("2027-11-07T06:55:00Z"), utc("2027-11-08T16:50:00Z")
        ])
    }

    func testEditingAStopPastAnotherKeepsItsIDButReplacingItDoesNot() throws {
        let day = try utc("2027-04-03T00:00:00Z")
        var trip = Trip(title: "换乘", zoneID: "GMT", days: [
            TripDay(date: day, stops: [
                Stop(minute: 540, title: "等车", place: "北站"), Stop(minute: 600, title: "早餐")
            ])
        ], stopReminder: true)
        let before = Reminders.plan(Library(trips: [trip]), now: day)
        let train = try XCTUnwrap(before.first)
        let breakfast = try XCTUnwrap(before.last)
        XCTAssertNotEqual(train.id, breakfast.id)

        trip.days[0].stops[0].minute = 690
        trip.days[0].stops[0].endMinute = 720
        trip.days[0].stops[0].title = "检票"
        trip.days[0].stops[0].place = "南站"
        let edited = Reminders.plan(Library(trips: [trip]), now: day)
        XCTAssertEqual(edited.map(\.id), [breakfast.id, train.id])
        XCTAssertEqual(edited.map(\.date), try [utc("2027-04-03T09:50:00Z"), utc("2027-04-03T11:20:00Z")])
        XCTAssertEqual(edited.map(\.body), ["10:00 · 早餐", "11:30–12:00 · 检票 · 南站"])

        trip.days[0].stops.removeFirst()
        trip.days[0].stops.append(Stop(minute: 690, endMinute: 720, title: "检票", place: "南站"))
        let replaced = Reminders.plan(Library(trips: [trip]), now: day)
        XCTAssertEqual(replaced.map(\.body), edited.map(\.body))
        XCTAssertEqual(replaced.first?.id, breakfast.id)
        let newID = try XCTUnwrap(replaced.last?.id)
        XCTAssertFalse(edited.map(\.id).contains(newID))
    }

    func testAdvancingAMidnightStopToTheCutoffDropsItsReminderBeforeTheVisit() throws {
        let day = try utc("2027-04-03T00:00:00Z")
        var trip = Trip(title: "夜航", zoneID: "GMT", days: [
            TripDay(date: day, stops: [Stop(minute: 6, title: "登船")])
        ], departureReminder: true, stopReminder: true)
        let departureAlert = try utc("2027-04-02T20:00:00Z")
        let stopAlert = try utc("2027-04-02T23:56:00Z")
        let initial = Library(trips: [trip])
        XCTAssertEqual(Reminders.plan(initial, now: departureAlert.addingTimeInterval(-1)).map(\.date),
                       [departureAlert, stopAlert])
        XCTAssertEqual(Reminders.plan(initial, now: departureAlert).map(\.date), [stopAlert])

        let now = try utc("2027-04-02T23:55:00Z")
        XCTAssertEqual(Reminders.plan(initial, now: now).map(\.date), [stopAlert])
        trip.days[0].stops[0].minute = 5
        XCTAssertEqual(Journey.next(trip, now: now)?.date, try utc("2027-04-03T00:05:00Z"))
        XCTAssertTrue(Reminders.plan(Library(trips: [trip]), now: now).isEmpty)
    }

    func testDeletingTheFirstDayMakesTheDepartureAlertFutureAgain() throws {
        let now = try utc("2027-04-03T08:00:00Z")
        var trip = Trip(title: "改期", zoneID: "GMT", days: [
            TripDay(date: try utc("2027-04-03T00:00:00Z"), stops: [Stop(minute: 540, title: "接站")]),
            TripDay(date: try utc("2027-04-04T00:00:00Z"), stops: [Stop(minute: 540, title: "入园")])
        ], departureReminder: true, stopReminder: true)
        let before = Reminders.plan(Library(trips: [trip]), now: now)
        let visit = try XCTUnwrap(before.last)
        XCTAssertEqual(before.map(\.body), ["09:00 · 接站", "09:00 · 入园"])

        trip.days.removeFirst()
        let after = Reminders.plan(Library(trips: [trip]), now: now)
        XCTAssertEqual(after.map(\.date), try [utc("2027-04-03T20:00:00Z"), utc("2027-04-04T08:50:00Z")])
        XCTAssertEqual(after.last?.id, visit.id)
        let departure = try XCTUnwrap(after.first)
        XCTAssertFalse(before.contains { $0.id == departure.id })

        trip.stopReminder = false
        XCTAssertEqual(Reminders.plan(Library(trips: [trip]), now: now).map(\.id), [departure.id])
        trip.departureReminder = false
        XCTAssertTrue(Reminders.plan(Library(trips: [trip]), now: now).isEmpty)
    }

    func testDeletingAnEarlyStopAdmitsTheOtherTripAtTheGlobalLimit() throws {
        let day = try utc("2027-04-03T00:00:00Z")
        let stops = (0..<64).map { Stop(minute: 60 + $0, title: "站 \($0)") }
        var early = Trip(title: "接驳", zoneID: "GMT", days: [TripDay(date: day, stops: stops)],
                         stopReminder: true)
        let late = Trip(title: "渡轮", zoneID: "GMT", days: [
            TripDay(date: day, stops: [Stop(minute: 180, title: "码头")])
        ], stopReminder: true)
        let full = Reminders.plan(Library(trips: [late, early]), now: day)
        XCTAssertEqual(full.count, 64)
        XCTAssertEqual(full.last?.date, try utc("2027-04-03T01:53:00Z"))
        XCTAssertFalse(full.contains { $0.title == "渡轮" })

        early.days[0].stops.removeFirst()
        let refilled = Reminders.plan(Library(trips: [late, early]), now: day)
        XCTAssertEqual(refilled.count, 64)
        XCTAssertEqual(refilled.dropLast().map(\.id), full.dropFirst().map(\.id))
        let removed = try XCTUnwrap(full.first)
        XCTAssertFalse(refilled.contains { $0.id == removed.id })
        let admitted = try XCTUnwrap(refilled.last)
        XCTAssertEqual(admitted.title, "渡轮")
        XCTAssertEqual(admitted.date, try utc("2027-04-03T02:50:00Z"))
        XCTAssertFalse(full.contains { $0.id == admitted.id })
    }

    @MainActor
    func testReimportingTheSameBookDoesNotReviveDeletedCopyReminderIDs() async throws {
        let now = try utc("2027-04-01T00:00:00Z")
        let original = Trip(title: "春游", zoneID: "GMT", currency: "USD", days: [
            TripDay(date: try utc("2027-04-03T00:00:00Z"), stops: [Stop(minute: 540, title: "集合")])
        ], departureReminder: true, stopReminder: true)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repo = Repository(root: root)
        try repo.write(Library(trips: [original], pinnedID: original.id))
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("spring.foldtrip")
        try Archive(trip: original).encoded().write(to: file)
        let store = TripStore(isolatedRepository: repo)
        let originalIDs = Reminders.plan(store.library, now: now).map(\.id)
        XCTAssertEqual(Set(originalIDs).count, 2)
        let departure = try utc("2027-04-02T20:00:00Z")
        let meeting = try utc("2027-04-03T08:50:00Z")

        var retired: Set<String>?
        for _ in 0..<2 {
            store.receive(file)
            var copy = try XCTUnwrap(store.trips.first { $0.id != original.id })
            XCTAssertEqual(copy.title, original.title)
            XCTAssertEqual(copy.days.first?.stops.first?.id, original.days.first?.stops.first?.id)
            XCTAssertEqual(Reminders.plan(store.library, now: now).map(\.id), originalIDs)
            let binding = try XCTUnwrap(store.trip(copy.id))
            copy.departureReminder = true
            copy.stopReminder = true
            binding.wrappedValue = copy
            store.flush()
            let both = Reminders.plan(try repo.read(), now: now)
            XCTAssertEqual(both.map(\.date), [departure, departure, meeting, meeting])
            let active = Set(both.map(\.id))
            XCTAssertEqual(active.count, 4)
            XCTAssertTrue(active.isSuperset(of: originalIDs))
            let copyIDs = active.subtracting(originalIDs)
            XCTAssertEqual(copyIDs.count, 2)
            if let retired { XCTAssertTrue(active.isDisjoint(with: retired)) }
            retired = copyIDs

            store.delete(copy.id)
            XCTAssertEqual(Reminders.plan(try repo.read(), now: now).map(\.id), originalIDs)
        }
    }
}
