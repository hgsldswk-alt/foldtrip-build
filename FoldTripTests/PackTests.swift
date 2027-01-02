import Foundation
import XCTest
@testable import FoldTrip

final class PackTests: XCTestCase {
    func testTemplatesHaveDistinctUsefulItems() {
        let templates = PackTemplates.all
        XCTAssertGreaterThanOrEqual(templates.count, 8)
        XCTAssertEqual(Set(templates.map(\.id)).count, templates.count)
        XCTAssertTrue(templates.allSatisfy { !$0.items.isEmpty })
        let items = templates.flatMap(\.items)
        XCTAssertGreaterThanOrEqual(Set(items).count, 60)
        XCTAssertFalse(items.contains(""))
        XCTAssertTrue(PackTemplates.sample.contains(where: \.checked))
    }

    func testApplyingTemplateTwicePreservesCheckedItems() throws {
        let names = try XCTUnwrap(PackTemplates.all.first?.items)
        let first = PackItem(title: try XCTUnwrap(names.first), checked: true)
        let once = PackTemplates.adding(names, to: [first])
        XCTAssertEqual(once.count, names.count)
        XCTAssertEqual(once.first, first)
        XCTAssertEqual(PackTemplates.adding(names, to: once), once)
    }

    func testSavedTemplateTravelsWithBackupButNotCheckedState() throws {
        let names = PackTemplates.sample.map(\.title)
        let custom = SavedPack(title: "Journey", items: names)
        let data = try Archive(library: Library(packingLists: [custom])).encoded()
        let copy = try XCTUnwrap(Archive.decode(data).library?.packingLists.first)
        XCTAssertEqual(copy, custom)
        let new = PackTemplates.adding(copy.items, to: [])
        XCTAssertEqual(new.map(\.title), names)
        XCTAssertFalse(new.contains { $0.checked })
    }

    func testCustomNamesAreTrimmedAndStoredWithTrip() throws {
        let entries = PackTemplates.adding([" USB ", "usb", "", "\n", "  Home keys\n"], to: [])
        XCTAssertEqual(entries.map(\.title), ["USB", "Home keys"])
        var trip = Trip(title: "Home", days: [TripDay(date: Date(timeIntervalSince1970: 0))])
        trip.pack = entries
        try trip.validate()
        let copy = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(trip))
        XCTAssertEqual(copy.pack, entries)
    }
}
