import XCTest
@testable import FoldTrip

final class JourneyTests: XCTestCase {
    func testSameInstantDifferentCalendarDays() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-04-02T14:59:00Z"))
        let depart = now.addingTimeInterval(120)
        XCTAssertEqual(Journey.daysUntil(depart, from: now, zoneID: "Asia/Tokyo"), 1)
        XCTAssertEqual(Journey.daysUntil(depart, from: now, zoneID: "America/New_York"), 0)
        XCTAssertEqual(Journey.daysUntil(now, from: depart, zoneID: "Asia/Tokyo"), -1)
    }

    func testWidgetPrefersCurrentTripThenClosestFuture() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-04-02T08:00:00Z"))
        func book(_ offset: Int) -> Trip {
            Trip(title: String(offset), zoneID: "Asia/Tokyo",
                 days: [TripDay(date: now.addingTimeInterval(Double(offset) * 86400))])
        }
        let set = [book(9), book(1), book(-4)]
        XCTAssertEqual(WidgetCache.choice(from: set, now: now)?.title, "1")
        XCTAssertEqual(WidgetCache.choice(from: set + [book(0)], now: now)?.title, "0")
        XCTAssertNil(WidgetCache.choice(from: [], now: now))
    }

    func testSpringAndAutumnCountLocalMidnights() throws {
        let zone = "America/Los_Angeles"
        let cal = Journey.calendar(zone)
        for (month, day, hours) in [(3, 14, 23), (11, 7, 25)] {
            let start = try XCTUnwrap(cal.date(from: DateComponents(year: 2027, month: month, day: day)))
            let end = try XCTUnwrap(cal.date(byAdding: .day, value: 1, to: start))
            XCTAssertEqual(end.timeIntervalSince(start), Double(hours) * 3600)
            XCTAssertEqual(Journey.daysUntil(end, from: start, zoneID: zone), 1)
        }
    }

    func testChronologicalNextIgnoresManualOrderAndUntimedNotes() throws {
        let cal = Journey.calendar("Asia/Tokyo")
        let date = try XCTUnwrap(cal.date(from: DateComponents(year: 2027, month: 4, day: 3)))
        let tomorrow = try XCTUnwrap(cal.date(byAdding: .day, value: 1, to: date))
        var trip = Trip(title: "A", zoneID: cal.timeZone.identifier, days: [
            TripDay(date: date, stops: [Stop(minute: 840, title: "B"), Stop(title: "C"), Stop(minute: 540, title: "A")]),
            TripDay(date: tomorrow, stops: [Stop(minute: 0, title: "D")])
        ])
        XCTAssertEqual(Journey.next(trip, now: date)?.stop.title, "A")
        XCTAssertEqual(Journey.next(trip, now: date.addingTimeInterval(540 * 60 + 1))?.stop.title, "B")
        XCTAssertEqual(Journey.next(trip, now: tomorrow.addingTimeInterval(-60))?.stop.title, "D")
        XCTAssertNil(Journey.next(trip, now: tomorrow.addingTimeInterval(1)))
        trip.departureReminder = true
        trip.stopReminder = true
        let notices = Reminders.plan(Library(trips: [trip]), now: date.addingTimeInterval(-86400))
        XCTAssertEqual(notices.count, 4)
        XCTAssertEqual(notices.first?.date, date.addingTimeInterval(-4 * 3600))
        XCTAssertEqual(notices.last?.date, tomorrow.addingTimeInterval(-600))
        XCTAssertEqual(Set(notices.map(\.id)).count, notices.count)
    }

    func testRebasePreservesSkippedDatesAcrossTimeZones() throws {
        let tokyo = Journey.calendar("Asia/Tokyo")
        let ny = Journey.calendar("America/New_York")
        let first = try XCTUnwrap(tokyo.date(from: DateComponents(year: 2027, month: 3, day: 13)))
        let newStart = try XCTUnwrap(ny.date(from: DateComponents(year: 2027, month: 3, day: 13)))
        let days = [TripDay(date: first), TripDay(date: first.addingTimeInterval(2 * 86400))]
        let moved = Journey.rebased(days, from: tokyo, start: newStart, to: ny)
        XCTAssertEqual(moved.map { ny.component(.day, from: $0.date) }, [13, 15])
        XCTAssertEqual(moved.map { ny.component(.hour, from: $0.date) }, [0, 0])
        XCTAssertEqual(moved.map(\.id), days.map(\.id))
    }
}
