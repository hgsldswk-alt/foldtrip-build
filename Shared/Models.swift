import Foundation

enum LayoutStyle: String, CaseIterable, Codable {
    case ticket, kraft, washi, grid, festival, snow
    var label: String {
        switch self {
        case .ticket: return tr("车票")
        case .kraft: return tr("牛皮纸")
        case .washi: return tr("和纸")
        case .grid: return tr("方格手账")
        case .festival: return tr("夏日祭")
        case .snow: return tr("雪国")
        }
    }
    var premium: Bool { self != .ticket && self != .kraft }
}

enum Paper: String, Codable, CaseIterable { case a4 = "A4", letter = "Letter" }

enum Transport: String, CaseIterable, Codable {
    case train, bus, walk, car, flight, food, hotel, sight, boat, bike
    var symbol: String {
        switch self {
        case .train: return "tram.fill"
        case .bus: return "bus.fill"
        case .walk: return "figure.walk"
        case .car: return "car.fill"
        case .flight: return "airplane"
        case .food: return "fork.knife"
        case .hotel: return "bed.double.fill"
        case .sight: return "camera.fill"
        case .boat: return "ferry.fill"
        case .bike: return "bicycle"
        }
    }
    var label: String {
        switch self {
        case .train: return tr("电车")
        case .bus: return tr("巴士")
        case .walk: return tr("步行")
        case .car: return tr("汽车")
        case .flight: return tr("飞机")
        case .food: return tr("用餐")
        case .hotel: return tr("住宿")
        case .sight: return tr("游览")
        case .boat: return tr("乘船")
        case .bike: return tr("骑行")
        }
    }
}

struct Stop: Identifiable, Codable, Equatable {
    var id = UUID()
    var minute: Int? = nil
    var endMinute: Int? = nil
    var title: String
    var place = ""
    var note = ""
    var cents = 0
    var transport: Transport = .sight

    var timeText: String {
        guard let minute else { return "•" }
        return clockText(minute) + (endMinute.map { "–" + clockText($0) } ?? "")
    }
}

struct TripDay: Identifiable, Codable, Equatable {
    var id = UUID()
    var date: Date
    var stops: [Stop] = []
}

struct PackItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var checked = false
}

struct Person: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
}

struct Expense: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var cents: Int
    var payer: UUID
    var participants: [UUID]
}

struct Transfer: Equatable {
    var from: String
    var to: String
    var cents: Int
}

struct MemoryPhoto: Identifiable, Codable, Equatable {
    var id = UUID()
    var photo: Data
    var caption = ""
}

struct Decoration: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: StickerKind
    var page: Int
    var x: Double = 0.5
    var y: Double = 0.5
    var scale: Double = 1
    var angle: Double = 0
}

struct Trip: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var zoneID = TimeZone.current.identifier
    var currency = Locale.current.currency?.identifier ?? "USD"
    var style: LayoutStyle = .ticket
    var scene: SceneArt = .kyoto
    var cover: Data? = nil
    var days: [TripDay]
    var pack: [PackItem] = []
    var people: [Person] = []
    var expenses: [Expense] = []
    var printSplit = false
    var memories: [MemoryPhoto] = []
    var stickers: [Decoration] = []
    var departureReminder = false
    var stopReminder = false

    var calendar: Calendar { Journey.calendar(zoneID) }
    var start: Date { days.first?.date ?? .distantFuture }
}

struct Preferences: Codable, Equatable {
    var paper: Paper = .a4
    var theme = 0
    var style: LayoutStyle = .ticket
    var haptics = true
}

struct SavedPack: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var items: [String]
}

struct Library: Codable, Equatable {
    var trips: [Trip] = []
    var settings = Preferences()
    var pinnedID: UUID? = nil
    var packingLists: [SavedPack] = []
}
