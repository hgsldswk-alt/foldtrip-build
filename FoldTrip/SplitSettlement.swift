import Foundation

enum Settlement {
    static let maxPeople = 16
    private static let wholeCurrencies: Set<String> = [
        "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW",
        "PYG", "RWF", "UGX", "VND", "VUV", "XAF", "XOF", "XPF"
    ]

    static func parseAmount(_ text: String) -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .widthInsensitive, locale: nil)
            .replacingOccurrences(of: ",", with: ".")
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !value.isEmpty, parts.count <= 2, value != ".",
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= 2,
              let whole = Int(parts[0].isEmpty ? "0" : String(parts[0])), whole < 1_000_000_000,
              let change = Int((fraction + "00").prefix(2)) else { return nil }
        return whole * 100 + change
    }

    static func allocation(_ cents: Int, currency: String, count: Int) -> (share: Int, extra: Int, unit: Int) {
        let unit = cents % 100 == 0 && wholeCurrencies.contains(currency) ? 100 : 1
        let (share, extra) = (cents / unit).quotientAndRemainder(dividingBy: max(1, count))
        return (share * unit, extra, unit)
    }

    static func balances(_ trip: Trip) -> [Int]? {
        guard trip.people.count <= maxPeople else { return nil }
        var indices: [UUID: Int] = [:]
        for (i, person) in trip.people.enumerated() {
            guard indices.updateValue(i, forKey: person.id) == nil else { return nil }
        }
        var net = [Int](repeating: 0, count: trip.people.count)
        var total = 0
        for bill in trip.expenses {
            guard let payer = indices[bill.payer], bill.cents > 0, bill.cents <= Int.max - total,
                  !bill.participants.isEmpty, Set(bill.participants).count == bill.participants.count else { return nil }
            total += bill.cents
            net[payer] += bill.cents
            let split = allocation(bill.cents, currency: trip.currency, count: bill.participants.count)
            for (order, id) in bill.participants.enumerated() {
                guard let index = indices[id] else { return nil }
                net[index] -= split.share + (order < split.extra ? split.unit : 0)
            }
        }
        return net
    }

    static func solve(_ trip: Trip) -> [Transfer] {
        guard let net = balances(trip) else { return [] }
        let active = net.indices.filter { net[$0] != 0 }
        guard !active.isEmpty else { return [] }
        let count = 1 << active.count
        var sums = [Int](repeating: 0, count: count)
        var groups = sums
        var previous = sums

        for mask in 1..<count {
            let first = mask.trailingZeroBitCount
            sums[mask] = sums[mask & (mask - 1)] + net[active[first]]
            var bits = mask
            var best = mask & (mask - 1)
            while bits != 0 {
                let candidate = mask ^ (bits & -bits)
                if groups[candidate] > groups[best] { best = candidate }
                bits &= bits - 1
            }
            groups[mask] = groups[best] + (sums[mask] == 0 ? 1 : 0)
            previous[mask] = best
        }

        var mask = count - 1
        var remaining = net
        var payments: [Transfer] = []
        var debtors: [Int] = []
        var creditors: [Int] = []
        while mask != 0 {
            let member = active[(mask ^ previous[mask]).trailingZeroBitCount]
            mask = previous[mask]
            if remaining[member] < 0 { debtors.append(member) }
            else { creditors.append(member) }
            guard sums[mask] == 0 else { continue }
            while let from = debtors.last, let to = creditors.last {
                let cents = min(-remaining[from], remaining[to])
                payments.append(Transfer(from: trip.people[from].name, to: trip.people[to].name, cents: cents))
                remaining[from] += cents
                remaining[to] -= cents
                if remaining[from] == 0 { debtors.removeLast() }
                if remaining[to] == 0 { creditors.removeLast() }
            }
        }
        return payments
    }
}
