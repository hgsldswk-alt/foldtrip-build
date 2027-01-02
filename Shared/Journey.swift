import Foundation

struct TimedStop: Identifiable {
    let date: Date
    let stop: Stop
    var id: UUID { stop.id }
}

enum Journey {
    static func calendar(_ zoneID: String) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zoneID) ?? .current
        return cal
    }

    static func daysUntil(_ departure: Date, from now: Date, zoneID: String) -> Int {
        let cal = calendar(zoneID)
        return cal.dateComponents([.day], from: cal.startOfDay(for: now),
                                  to: cal.startOfDay(for: departure)).day ?? 0
    }

    static func at(_ minute: Int, on date: Date, in cal: Calendar) -> Date? {
        guard (0..<1440).contains(minute),
              let time = cal.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date),
              cal.isDate(time, inSameDayAs: date) else { return nil }
        return time
    }

    static func schedule(_ trip: Trip) -> [TimedStop] {
        let cal = trip.calendar
        var entries: [TimedStop] = []
        for day in trip.days {
            for stop in day.stops {
                if let minute = stop.minute, let time = at(minute, on: day.date, in: cal) {
                    entries.append(TimedStop(date: time, stop: stop))
                }
            }
        }
        return entries.sorted { $0.date < $1.date }
    }

    static func next(_ trip: Trip, now: Date) -> TimedStop? {
        schedule(trip).first { $0.date >= now }
    }

    static func countdown(_ trip: Trip, now: Date) -> String {
        let difference = daysUntil(trip.start, from: now, zoneID: trip.zoneID)
        if difference == 1 { return tr("明天出发") }
        if difference > 0 { return fmt("还有 %d 天", difference) }
        if difference == 0 { return tr("今天出发") }
        if let last = trip.days.last, daysUntil(last.date, from: now, zoneID: trip.zoneID) >= 0 {
            return tr("旅途中")
        }
        return tr("已归来")
    }

    static func rebased(_ days: [TripDay], from old: Calendar, start: Date, to cal: Calendar) -> [TripDay] {
        guard let first = days.first else { return [] }
        return days.map { day in
            var copy = day
            let offset = old.dateComponents([.day], from: old.startOfDay(for: first.date),
                                            to: old.startOfDay(for: day.date)).day ?? 0
            copy.date = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: start)) ?? start
            return copy
        }
    }
}

enum Launch {
    static let isUnitHost: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["FOLDTRIP_UNIT_HOST"] == "1" ||
            env["XCTestBundlePath"]?.hasSuffix("/FoldTripTests.xctest") == true
    }()

    static let demo: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-demo"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }()
}

enum WidgetCache {
    static let group = "group.com.hgsldswk.foldtrip"
    static var unlocked: Bool {
        get { UserDefaults(suiteName: group)?.bool(forKey: "unlocked") ?? false }
        set { UserDefaults(suiteName: group)?.set(newValue, forKey: "unlocked") }
    }

    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("next.json")
    }

    static func publish(_ library: Library) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        var items = library.trips
        if let pin = library.pinnedID { items = items.filter { $0.id == pin } }
        let light = items.map { trip -> Trip in
            var item = Trip(id: trip.id, title: trip.title, zoneID: trip.zoneID, days: trip.days)
            for i in item.days.indices {
                for j in item.days[i].stops.indices { item.days[i].stops[j].note = "" }
            }
            return item
        }
        try JSONEncoder().encode(light).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func choice(from trips: [Trip], now: Date) -> Trip? {
        let sorted = trips.sorted { $0.start < $1.start }
        return sorted.first { trip in
            guard let last = trip.days.last else { return false }
            return Journey.daysUntil(last.date, from: now, zoneID: trip.zoneID) >= 0
        } ?? sorted.last
    }
}
