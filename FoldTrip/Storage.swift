import Foundation
import ImageIO

enum TravelIssue: LocalizedError {
    case invalid, save, missing, photo, limit
    var errorDescription: String? {
        switch self {
        case .invalid: return tr("文件损坏或版本不兼容，原旅册已保留。")
        case .save: return tr("无法写入，请检查储存空间再试。")
        case .missing: return tr("无法读取旅册。请在设置中恢复备份。")
        case .photo: return tr("照片读取失败，请选一张本机照片。")
        case .limit: return tr("免费版可创建两本旅册。")
        }
    }
}

struct Archive: Codable {
    var version = 1
    var library: Library? = nil
    var trip: Trip? = nil

    func validate() throws {
        guard version == 1, (library == nil) != (trip == nil) else { throw TravelIssue.invalid }
        if let trip { try trip.validate() }
        if let library {
            guard Palette.fills.indices.contains(library.settings.theme),
                  Set(library.packingLists.map(\.id)).count == library.packingLists.count,
                  library.packingLists.allSatisfy({ !$0.title.isEmpty && !$0.items.isEmpty }),
                  Set(library.trips.map(\.id)).count == library.trips.count,
                  library.pinnedID.map({ id in library.trips.contains { $0.id == id } }) ?? true
            else { throw TravelIssue.invalid }
            for item in library.trips { try item.validate() }
        }
    }

    static func decode(_ data: Data) throws -> Archive {
        guard let archive = try? JSONDecoder().decode(Archive.self, from: data) else { throw TravelIssue.invalid }
        try archive.validate()
        return archive
    }

    func encoded() throws -> Data {
        try validate()
        return try JSONEncoder().encode(self)
    }
}

extension Trip {
    func validate() throws {
        func unique<T: Identifiable>(_ items: [T]) -> Bool {
            Set(items.map(\.id)).count == items.count
        }
        func validPhoto(_ data: Data) -> Bool {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = props[kCGImagePropertyPixelWidth] as? Int,
                  let h = props[kCGImagePropertyPixelHeight] as? Int else { return false }
            return (1...4096).contains(w) && (1...4096).contains(h)
        }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              TimeZone(identifier: zoneID) != nil, currency.count == 3,
              !days.isEmpty, unique(days), unique(days.flatMap(\.stops)), unique(pack),
              unique(people), unique(expenses), unique(memories), unique(stickers),
              people.allSatisfy({ !$0.name.isEmpty && $0.name.count <= 30 }),
              Set(people.map(\.name)).count == people.count,
              expenses.allSatisfy({ $0.cents <= 99_999_999_999 }),
              Settlement.balances(self) != nil,
              cover.map(validPhoto) ?? true, memories.allSatisfy({ validPhoto($0.photo) })
        else { throw TravelIssue.invalid }
        var previous: Date?
        let cal = calendar
        for day in days {
            let year = cal.component(.year, from: day.date)
            let date = cal.startOfDay(for: day.date)
            guard (1...9999).contains(year), previous.map({ date > $0 }) ?? true else { throw TravelIssue.invalid }
            previous = date
            for stop in day.stops {
                guard (0...99_999_999_999).contains(stop.cents),
                      [stop.minute, stop.endMinute].compactMap({ $0 }).allSatisfy({ (0..<1440).contains($0) })
                else { throw TravelIssue.invalid }
            }
        }
        for sticker in stickers {
            guard (1...4096).contains(sticker.page), (0...1).contains(sticker.x),
                  (0...1).contains(sticker.y), (0.01...12).contains(sticker.scale), sticker.angle.isFinite
            else { throw TravelIssue.invalid }
        }
    }
}

struct Repository {
    static var local: Repository {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Repository(root: base.appendingPathComponent("FoldTrip", isDirectory: true))
    }
    let root: URL
    private var main: URL { root.appendingPathComponent("library.foldbackup") }
    private var folder: URL { root.appendingPathComponent("Daily", isDirectory: true) }

    func read() throws -> Library {
        guard FileManager.default.fileExists(atPath: main.path) else { return Library() }
        guard let library = try Archive.decode(Data(contentsOf: main)).library else { throw TravelIssue.invalid }
        return library
    }

    func write(_ library: Library) throws {
        let bytes = try Archive(library: library).encoded()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try bytes.write(to: main, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func backups() throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "foldbackup" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func snapshot(now: Date = Date()) throws {
        _ = try backups()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let url = folder.appendingPathComponent(formatter.string(from: now) + ".foldbackup")
        guard !FileManager.default.fileExists(atPath: url.path),
              FileManager.default.fileExists(atPath: main.path) else { return }
        let bytes = try Data(contentsOf: main, options: .mappedIfSafe)
        guard let library = try Archive.decode(bytes).library, !library.trips.isEmpty else { return }
        try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        for old in try backups().dropFirst(7) { try FileManager.default.removeItem(at: old) }
    }
}
