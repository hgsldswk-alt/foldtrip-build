import Foundation
import XCTest
@testable import FoldTrip

final class SplitTests: XCTestCase {
    private func trip(_ net: [Int]) -> Trip {
        let people = net.indices.map { Person(name: String($0)) }
        let expenses = net.indices.dropFirst().compactMap { i -> Expense? in
            guard net[i] != 0 else { return nil }
            let payer = net[i] > 0 ? i : 0
            let other = net[i] > 0 ? 0 : i
            return Expense(title: "Test", cents: abs(net[i]), payer: people[payer].id, participants: [people[other].id])
        }
        return Trip(title: "Test", days: [TripDay(date: Date(timeIntervalSince1970: 0))],
                    people: people, expenses: expenses)
    }

    private func check(_ net: [Int], count: Int) throws {
        let input = trip(net)
        XCTAssertEqual(Settlement.balances(input), net)
        let output = Settlement.solve(input)
        XCTAssertEqual(output.count, count, "\(net)")
        var result = net
        for payment in output {
            let from = try XCTUnwrap(Int(payment.from))
            let to = try XCTUnwrap(Int(payment.to))
            XCTAssertLessThan(net[from], 0)
            XCTAssertGreaterThan(net[to], 0)
            XCTAssertGreaterThan(payment.cents, 0)
            result[from] += payment.cents
            result[to] -= payment.cents
        }
        XCTAssertTrue(result.allSatisfy { $0 == 0 })
    }

    func testLargestFirstGreedyWouldNeedFivePayments() throws {
        try check([8, 7, 5, -10, -8, -2], count: 4)
        try check([0, 0, 0], count: 0)
        try check([-5, -3, 8], count: 2)
        try check(Array(repeating: [7, -7], count: 8).flatMap { $0 }, count: 8)
    }

    func testAllSmallGroupsAgainstIndependentSearch() throws {
        func minimum(_ values: [Int]) -> Int {
            let active = values.filter { $0 != 0 }
            guard let first = active.first else { return 0 }
            var best = active.count - 1
            for i in active.indices.dropFirst() where first * active[i] < 0 {
                var rest = active
                rest[i] += first
                rest.removeFirst()
                best = min(best, 1 + minimum(rest))
            }
            return best
        }
        for number in 0..<256 {
            let values = (0..<4).map { i in [-2, -1, 1, 2][(number >> (i * 2)) & 3] }
            let net = values + [-values.reduce(0, +)]
            try check(net, count: minimum(net))
        }
    }

    func testRemainderAndPayerOutsideSplit() throws {
        var input = trip([0, 0, 0])
        let ids = input.people.map(\.id)
        input.expenses = [Expense(title: "Lunch", cents: 101, payer: ids[0], participants: [ids[1], ids[2]])]
        XCTAssertEqual(Settlement.balances(input), [101, -51, -50])
        input.expenses[0].participants = [ids[2], ids[0], ids[1]]
        XCTAssertEqual(Settlement.balances(input), [67, -33, -34])
        try input.validate()
    }

    func testWholeYenAndFractionalDollars() {
        var input = trip([0, 0, 0])
        let ids = input.people.map(\.id)
        input.expenses = [Expense(title: "Tea", cents: 10_000, payer: ids[0], participants: ids)]
        input.currency = "JPY"
        XCTAssertEqual(Settlement.balances(input), [6600, -3300, -3300])
        input.currency = "USD"
        XCTAssertEqual(Settlement.balances(input), [6666, -3333, -3333])
    }

    func testCorruptOrOversizedGroupsAreRejected() {
        var invalid = trip([1, -1])
        invalid.expenses[0].participants = []
        XCTAssertNil(Settlement.balances(invalid))
        invalid.expenses[0].participants = [UUID()]
        XCTAssertNil(Settlement.balances(invalid))
        invalid.expenses[0].participants = Array(repeating: invalid.people[0].id, count: 2)
        XCTAssertNil(Settlement.balances(invalid))
        XCTAssertNil(Settlement.balances(trip(Array(repeating: 0, count: 17))))
    }

    func testExactTwoDecimalInput() {
        XCTAssertEqual(Settlement.parseAmount(" １２．０９ "), 1209)
        XCTAssertEqual(Settlement.parseAmount("19,9"), 1990)
        XCTAssertEqual(Settlement.parseAmount(".08"), 8)
        XCTAssertEqual(Settlement.parseAmount("0"), 0)
        XCTAssertEqual(Settlement.parseAmount("999999999.99"), 99_999_999_999)
        for invalid in ["", ".","-1", "1e3", "1.234", "1,000.00", "1000000000", "18446744073709551615"] {
            XCTAssertNil(Settlement.parseAmount(invalid))
        }
    }
}
