import Foundation

enum PasteParser {
    private static let datePattern = try! NSRegularExpression(
        pattern: #"^(?:(\d{4})\s*[-./／．年]\s*)?(\d{1,2})\s*[/／.．月-]\s*(\d{1,2})(?!\d)\s*日?"#)
    private static let dayPattern = try! NSRegularExpression(
        pattern: #"(?i)^(?:(?:day|ｄａｙ)\s*(\d{1,4})(?!\d)|第?\s*(\d{1,4})\s*(?:日目|天|日))"#)
    private static let timePattern = try! NSRegularExpression(
        pattern: #"(?i)^(午前|午後|上午|下午|晚上|早上|中午|a\.?m\.?|p\.?m\.?)?\s*(\d{1,2})(?!\d)(?:\s*[:：]\s*(\d{1,2})(?!\d)|\s*[時时點点](?:钟|鐘)?\s*(半|\d{1,2}(?!\d)分?)?)?(?:\s*([ap]\.?m\.?)(?![a-z]))?"#)
    private static let rangePattern = try! NSRegularExpression(pattern: #"(?i)^\s*(?:[-~〜～–—至到]|to\s+)\s*"#)
    private static let prefix = try! NSRegularExpression(pattern: #"^\s*(?:[-*•・●▪]\s*|\d{1,2}[)）]\s*)?"#)

    private struct Match {
        let parts: [String]
        let rest: String

        init?(_ pattern: NSRegularExpression, _ line: String) {
            let range = NSRange(line.startIndex..., in: line)
            guard let found = pattern.firstMatch(in: line, range: range),
                  let whole = Range(found.range, in: line) else { return nil }
            parts = (0..<found.numberOfRanges).map { i in
                guard let r = Range(found.range(at: i), in: line) else { return "" }
                return String(line[r])
            }
            rest = String(line[whole.upperBound...]).trimmingCharacters(in: .whitespaces)
        }

        func number(_ index: Int) -> Int? {
            let digits = parts[index].compactMap(\.wholeNumberValue)
            guard !digits.isEmpty else { return nil }
            return digits.reduce(0) { $0 * 10 + $1 }
        }

        var title: String { String(rest.drop(while: { " \t:：|｜".contains($0) })) }
    }

    private static func heading(_ line: String, start: Date, near: Date, calendar: Calendar) -> (Date, String)? {
        if let match = Match(dayPattern, line), let day = match.number(1) ?? match.number(2), day > 0,
           let date = calendar.date(byAdding: .day, value: day - 1, to: start),
           (1...9999).contains(calendar.component(.year, from: date)) {
            return (date, match.title)
        }
        guard let match = Match(datePattern, line), let month = match.number(2), let day = match.number(3) else {
            return nil
        }
        let baseYear = calendar.component(.year, from: near)
        let years = match.number(1).map { [$0] } ?? [baseYear, baseYear + 1, baseYear - 1]
        let dates = years.compactMap { year -> Date? in
            let components = DateComponents(year: year, month: month, day: day)
            guard (1...9999).contains(year), components.isValidDate(in: calendar),
                  let date = calendar.date(from: components) else { return nil }
            return calendar.startOfDay(for: date)
        }
        guard let date = dates.min(by: { abs($0.timeIntervalSince(near)) < abs($1.timeIntervalSince(near)) })
        else { return nil }
        return (date, match.title)
    }

    private static func time(_ line: String) -> (minute: Int, tail: String)? {
        guard let match = Match(timePattern, line), var hour = match.number(2) else { return nil }
        let parts = match.parts
        let period = (parts[1] + parts[5]).lowercased().replacingOccurrences(of: ".", with: "")
        guard !period.isEmpty || parts[0].rangeOfCharacter(from: CharacterSet(charactersIn: ":：時时點点")) != nil
        else { return nil }
        let minute = parts[4] == "半" ? 30 : (match.number(3) ?? match.number(4) ?? 0)
        guard hour < 24, minute < 60, period.isEmpty || (1...12).contains(hour) else { return nil }
        if ["午後", "下午", "晚上", "pm"].contains(period), hour < 12 { hour += 12 }
        if period == "中午", hour < 6 { hour += 12 }
        if ["午前", "上午", "早上", "am"].contains(period), hour == 12 { hour = 0 }
        return (hour * 60 + minute, match.title)
    }

    static func parse(_ source: String, start: Date, calendar: Calendar) -> [TripDay] {
        let first = calendar.startOfDay(for: start)
        var day = TripDay(date: first)
        var days: [TripDay] = []
        var pending: [String] = []
        var hasHeading = false
        func flush() {
            if day.stops.isEmpty && (hasHeading || !pending.isEmpty) {
                day.stops.append(Stop(title: tr("行程备注"), note: pending.joined(separator: "\n")))
            }
            if !day.stops.isEmpty { days.append(day) }
            pending.removeAll()
        }
        for raw in source.components(separatedBy: .newlines) {
            guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            var line = Match(prefix, raw)?.rest ?? raw
            var note = raw
            if let (date, tail) = heading(line, start: first, near: day.date, calendar: calendar) {
                if hasHeading || !day.stops.isEmpty { flush() }
                day = TripDay(date: date)
                hasHeading = true
                guard !tail.isEmpty else { continue }
                line = tail
                note = tail
            }
            if let startTime = time(line) {
                var title = startTime.tail
                var end: Int?
                if let link = Match(rangePattern, title), let finish = time(link.rest) {
                    end = finish.minute
                    title = finish.tail
                }
                day.stops.append(Stop(minute: startTime.minute, endMinute: end,
                                      title: title.isEmpty ? tr("待定行程") : title,
                                      note: pending.joined(separator: "\n")))
                pending.removeAll()
            } else if day.stops.isEmpty {
                pending.append(note)
            } else {
                let last = day.stops.count - 1
                let separator = day.stops[last].note.isEmpty ? "" : "\n"
                day.stops[last].note += separator + note
            }
        }
        flush()
        return merge(days, into: [], calendar: calendar)
    }

    static func merge(_ new: [TripDay], into existing: [TripDay], calendar: Calendar) -> [TripDay] {
        var result = existing
        var byDate: [Date: Int] = [:]
        for index in result.indices { byDate[calendar.startOfDay(for: result[index].date)] = index }
        for day in new {
            let key = calendar.startOfDay(for: day.date)
            if let index = byDate[key] {
                result[index].stops.append(contentsOf: day.stops)
            } else {
                byDate[key] = result.count
                result.append(day)
            }
        }
        return result.sorted { $0.date < $1.date }
    }
}
