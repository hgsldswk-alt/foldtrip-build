import SwiftUI
import UIKit

@MainActor
enum Demo {
    static let zone = "Asia/Tokyo"
    static var first: Date {
        Journey.calendar(zone).date(from: DateComponents(year: 2027, month: 4, day: 3)) ?? Date()
    }
    static var now: Date {
        let cal = Journey.calendar(zone)
        if Launch.demo == "today" { return Journey.at(560, on: first, in: cal) ?? first }
        return cal.date(byAdding: .day, value: -6, to: first) ?? first
    }

    static func library() -> Library {
        var trip = sample(start: first)
        trip.departureReminder = true
        trip.stopReminder = true
        trip.memories = [
            photo(.kyoto, tr("在樱花树下等电车")),
            photo(.coast, tr("海边灯塔"))
        ].compactMap { $0 }
        trip.printSplit = true
        var tokyo = Trip(title: tr("东京漫步"), zoneID: zone, currency: "JPY",
                         style: .washi, scene: .kyoto, days: [TripDay(date: first.addingTimeInterval(86400 * 60))])
        tokyo.stickers = [Decoration(kind: .camera, page: 1, x: 0.8, y: 0.6, angle: 8)]
        let hokkaido = Trip(title: tr("北海道之行"), zoneID: zone, currency: "JPY",
                            style: .snow, scene: .alpine, days: [TripDay(date: first.addingTimeInterval(86400 * 240))])
        return Library(trips: [trip, tokyo, hokkaido])
    }

    private static func photo(_ scene: SceneArt, _ caption: String) -> MemoryPhoto? {
        guard let image = ArtCatalog.image(named: "Scene_" + scene.rawValue),
              let jpeg = image.jpegData(compressionQuality: 0.92) else { return nil }
        return MemoryPhoto(photo: jpeg, caption: caption)
    }

    static func sample(start: Date) -> Trip {
        let cal = Journey.calendar(zone)
        func day(_ offset: Int, _ stops: [Stop]) -> TripDay {
            TripDay(date: cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: start)) ?? start, stops: stops)
        }
        let days = [
            day(0, [
                Stop(minute: 510, title: tr("京都站集合"), place: tr("中央口"), note: tr("先寄存行李"), transport: .train),
                Stop(minute: 585, title: tr("嵯峨野小火车"), place: tr("嵯峨站"), cents: 88000, transport: .train),
                Stop(minute: 720, title: tr("竹林午餐"), place: tr("岚山"), cents: 160000, transport: .food),
                Stop(minute: 990, title: tr("桥边看晚霞"), place: tr("渡月桥"), transport: .walk)
            ]),
            day(1, [
                Stop(minute: 480, title: tr("清水寺晨游"), place: tr("清水寺")),
                Stop(minute: 660, title: tr("石板路散步"), place: tr("二年坂"), transport: .walk),
                Stop(minute: 840, title: tr("抹茶和团子"), place: tr("祇园"), cents: 95000, transport: .food),
                Stop(minute: 1095, title: tr("鸭川的灯火"), place: tr("四条大桥"))
            ]),
            day(2, [
                Stop(minute: 540, title: tr("逛早市"), place: tr("锦市场"), transport: .walk),
                Stop(minute: 750, title: tr("拉面午餐"), place: tr("京都站"), cents: 120000, transport: .food),
                Stop(minute: 940, title: tr("新干线返程"), place: tr("京都站"), transport: .train)
            ])
        ]
        let people = [Person(name: tr("小夏")), Person(name: tr("阿凛")), Person(name: tr("晴子"))]
        let bills = [
            Expense(title: tr("车票"), cents: 264000, payer: people[0].id, participants: people.map(\.id)),
            Expense(title: tr("竹林午餐"), cents: 480000, payer: people[1].id, participants: people.map(\.id)),
            Expense(title: tr("抹茶和团子"), cents: 190000, payer: people[0].id, participants: [people[0].id, people[2].id])
        ]
        return Trip(title: tr("京都赏樱小旅行"), zoneID: zone, currency: "JPY", days: days,
                    pack: PackTemplates.sample, people: people, expenses: bills,
                    stickers: [
                        Decoration(kind: .train, page: 1, x: 0.22, y: 0.49, scale: 1.05, angle: -9),
                        Decoration(kind: .camera, page: 2, x: 0.82, y: 0.84, scale: 0.85, angle: 11),
                        Decoration(kind: .ramen, page: 4, x: 0.75, y: 0.79, angle: -10)
                    ])
    }
}
