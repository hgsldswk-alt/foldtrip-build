import Foundation
import XCTest
@testable import FoldTrip

final class PasteTests: XCTestCase {
    private let calendar = Journey.calendar("Asia/Tokyo")

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    private func parse(_ source: String) -> [TripDay] {
        PasteParser.parse(source, start: date(2026, 12, 28), calendar: calendar)
    }

    func testMixedHeadingsAndRange() throws {
        let days = parse("""
        12/28
        9:30 Pick up tickets
        12月29日
        10:00〜11:00 馆内参观
        第 3 天 14点半 返程
        """)
        XCTAssertEqual(days.map(\.date), [date(2026, 12, 28), date(2026, 12, 29), date(2026, 12, 30)])
        let stops = days.flatMap(\.stops)
        XCTAssertEqual(stops.compactMap(\.minute), [570, 600, 870])
        let visit = try XCTUnwrap(stops.first(where: { $0.endMinute != nil }))
        XCTAssertEqual(visit.endMinute, 660)
        XCTAssertEqual(visit.title, "馆内参观")
    }

    func testJapaneseWidthAndNotes() throws {
        let days = parse("切符を忘れずに\r\n１日目\r\n９時半 集合\r\n  西口で！\r\n2日目\n午後３時１５分 お茶\n１７：００～１８：３０ 夕食")
        let first = try XCTUnwrap(days.first?.stops.first)
        XCTAssertEqual(first.note, "切符を忘れずに\n  西口で！")
        XCTAssertEqual(first.title, "集合")
        XCTAssertEqual(days.flatMap(\.stops).compactMap(\.minute), [570, 915, 1020])
        XCTAssertEqual(days.last?.stops.last?.endMinute, 1110)
    }

    func testFullWidthDayAndTime() {
        let days = parse("Ｄａｙ ２\n０９：１５ Train")
        XCTAssertEqual(days.first?.date, date(2026, 12, 29))
        XCTAssertEqual(days.first?.stops.first?.minute, 555)
    }

    func testEnglishOffsetsAndUnmatchedLines() throws {
        let days = parse("DAY 1: Ueno\n• 12:00 am Hotel\nCall if late\nDay 3\n12 PM Lunch\n2:15 pm to 4:30 pm Walk")
        XCTAssertEqual(days.last?.date, date(2026, 12, 30))
        XCTAssertEqual(days.first?.stops.first?.note, "Ueno\nCall if late")
        XCTAssertEqual(days.flatMap(\.stops).compactMap(\.minute), [0, 720, 855])
        XCTAssertEqual(days.last?.stops.last?.endMinute, 990)
        XCTAssertEqual(days.last?.stops.last?.title, "Walk")
    }

    func testNewYearLeapDayAndSameDayMerge() {
        let days = parse("12/31 23:45 Fireworks\n1/1 00:05 Bus\n2028-02-29 18:30 Train\n2028年2月29日\n19:15 Transfer")
        XCTAssertEqual(days.map(\.date), [date(2026, 12, 31), date(2027, 1, 1), date(2028, 2, 29)])
        XCTAssertEqual(days.last?.stops.map(\.title), ["Train", "Transfer"])
        let existing = TripDay(date: date(2027, 1, 1), stops: [Stop(title: "Keep me")])
        let result = PasteParser.merge(days, into: [existing], calendar: calendar)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.first(where: { $0.id == existing.id })?.stops.map(\.title), ["Keep me", "Bus"])
    }

    func testUnknownAndInvalidLinesNeverDisappear() throws {
        let source = "2/30\n24:15 Not a real time\n9:63 Also invalid\n行李先放前台\n✅ A班"
        let days = parse(source)
        let only = try XCTUnwrap(days.first?.stops.first)
        XCTAssertNil(only.minute)
        XCTAssertEqual(only.note, source)
        XCTAssertTrue(parse("   \n\t").isEmpty)
    }

    func testDayOffsetsRespectLocalClockWhenDayIsShort() {
        let local = Journey.calendar("America/Los_Angeles")
        let start = local.date(from: DateComponents(year: 2027, month: 3, day: 14))!
        let days = PasteParser.parse("Day 2\n8:35 Train", start: start, calendar: local)
        XCTAssertEqual(days.first?.date, local.date(from: DateComponents(year: 2027, month: 3, day: 15)))
    }
}
