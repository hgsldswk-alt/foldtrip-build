import CoreText
import UIKit

extension Paper {
    var sheetSize: CGSize {
        switch self {
        case .a4: return CGSize(width: 297 * 72 / 25.4, height: 210 * 72 / 25.4)
        case .letter: return CGSize(width: 792, height: 612)
        }
    }
}

enum BookLine {
    case time(String, String, String)
    case title(String)
    case place(String)
    case note(String)
    case check(Bool, String)
    case amount(String)

    var height: CGFloat {
        switch self {
        case .time: return 12
        case .title: return 14
        case .check, .amount: return 13
        case .place, .note: return 11
        }
    }

    var text: String {
        switch self {
        case .time(let transport, let time, let cost): return [transport, time, cost].joined(separator: " ")
        case .title(let text), .place(let text), .note(let text),
             .check(_, let text), .amount(let text): return text
        }
    }
}

struct BookBlock {
    var lines: [BookLine]
    var height: CGFloat { lines.reduce(7) { $0 + $1.height } }
}

enum BookLeaf {
    case cover
    case details([BookBlock])
    case day(Int, [BookBlock])
    case packing([BookBlock])
    case memory(Int, [BookBlock])
    case memo
    case settlement([BookBlock])
    case back
}

struct BookLayout {
    let paper: Paper
    let pages: [BookLeaf]

    var sheetCount: Int { pages.count / 8 }
    var leafSize: CGSize { Imposition.leafSize(in: paper.sheetSize) }

    init(trip: Trip, paper: Paper) {
        self.paper = paper
        let size = Imposition.leafSize(in: paper.sheetSize)
        let width = size.width - 44
        let height = size.height - 65
        var contents: [BookLeaf] = []

        let titles = Self.wrap(trip.title, width: width, size: 11, bold: true).map(BookLine.title)
        if titles.count > 2 {
            contents += Self.paginate([titles], height: height).map(BookLeaf.details)
        }
        for (index, day) in trip.days.enumerated() {
            let stops: [[BookLine]] = day.stops.map { stop in
                let cost = stop.cents == 0 ? "" : money(stop.cents, trip.currency)
                var lines: [BookLine] = [.time(stop.transport.symbol, stop.timeText, cost)]
                lines += Self.wrap(stop.title, width: width, size: 11, bold: true).map(BookLine.title)
                lines += Self.wrap(stop.place, width: width - 13).map(BookLine.place)
                lines += Self.wrap(stop.note, width: width).map(BookLine.note)
                return lines
            }
            let sections = Self.paginate(stops, height: height)
            if sections.isEmpty { contents.append(.day(index, [])) }
            contents += sections.map { .day(index, $0) }
        }
        let pack: [[BookLine]] = trip.pack.map { item in
            var lines = Self.wrap(item.title, width: width - 16, size: 10)
            guard !lines.isEmpty else { return [] }
            let first = lines.removeFirst()
            return [.check(item.checked, first)] + lines.map(BookLine.note)
        }
        contents += Self.paginate(pack, height: height).map(BookLeaf.packing)

        for (index, memory) in trip.memories.enumerated() {
            let captions = Self.wrap(memory.caption, width: width, size: 10).map(BookLine.note)
            let first = Array(captions.prefix(4))
            contents.append(.memory(index, first.isEmpty ? [] : [BookBlock(lines: first)]))
            contents += Self.paginate([Array(captions.dropFirst(4))], height: height).map(BookLeaf.details)
        }

        var lastLeaf: BookLeaf = .back
        if trip.printSplit {
            let rows: [[BookLine]] = Settlement.solve(trip).map { transfer in
                let route = transfer.from + "  →  " + transfer.to
                var lines = Self.wrap(route, width: width, size: 11, bold: true).map(BookLine.title)
                lines.append(.amount(money(transfer.cents, trip.currency)))
                return lines
            }
            var sections = Self.paginate(rows, height: height)
            lastLeaf = .settlement(sections.popLast() ?? [])
            contents += sections.map(BookLeaf.settlement)
        }

        let lastSticker = trip.stickers.map(\.page).max() ?? 0
        let count = max(1, (contents.count + 5) / 6, (min(lastSticker, 4096) + 7) / 8)
        var result: [BookLeaf] = []
        for volume in 0..<count {
            result.append(.cover)
            for index in (volume * 6)..<(volume * 6 + 6) {
                result.append(contents.indices.contains(index) ? contents[index] : .memo)
            }
            result.append(volume == count - 1 ? lastLeaf : .back)
        }
        pages = result
    }

    static func wrap(_ text: String, width: CGFloat, size: CGFloat = 9, bold: Bool = false) -> [String] {
        guard !text.isEmpty else { return [] }
        let font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        var lines: [String] = []
        for paragraph in text.components(separatedBy: "\n") {
            guard !paragraph.isEmpty else { lines.append(""); continue }
            let attributed = NSAttributedString(string: paragraph, attributes: [.font: font])
            let typesetter = CTTypesetterCreateWithAttributedString(attributed as CFAttributedString)
            let source = paragraph as NSString
            var offset = 0
            while offset < source.length {
                var length = CTTypesetterSuggestLineBreak(typesetter, offset, Double(width))
                if length == 0 { length = source.rangeOfComposedCharacterSequence(at: offset).length }
                lines.append(source.substring(with: NSRange(location: offset, length: length)))
                offset += length
            }
        }
        return lines
    }

    static func paginate(_ entries: [[BookLine]], height: CGFloat) -> [[BookBlock]] {
        var result: [[BookBlock]] = []
        var current: [BookBlock] = []
        var used: CGFloat = 0
        for entry in entries where !entry.isEmpty {
            let block = BookBlock(lines: entry)
            if used > 0 && used + block.height > height {
                result.append(current)
                current = []
                used = 0
            }
            var portion: [BookLine] = []
            used += 7
            for line in entry {
                if !portion.isEmpty && used + line.height > height {
                    current.append(BookBlock(lines: portion))
                    result.append(current)
                    current = []
                    portion = []
                    used = 7
                }
                portion.append(line)
                used += line.height
            }
            current.append(BookBlock(lines: portion))
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
