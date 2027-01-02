import SwiftUI
import UIKit

extension Decoration {
    func size(on page: CGSize) -> CGSize {
        let width = page.width * (kind.isTape ? 0.4 : 0.23) * CGFloat(scale)
        return CGSize(width: width, height: kind.isTape ? width * 0.32 : width)
    }

    func center(on page: CGSize) -> CGPoint {
        CGPoint(x: CGFloat(x) * page.width, y: CGFloat(y) * page.height)
    }
}

struct BookStickerMotion: Equatable {
    let item: Decoration
    let started: Date
    let removing: Bool
    let from: Double

    init(item: Decoration, at date: Date, removing: Bool = false, previous: BookStickerMotion? = nil) {
        self.item = item
        started = date
        self.removing = removing
        if removing, let previous, previous.item.id == item.id {
            from = previous.contact(at: date)
        } else {
            from = removing ? 1 : 0
        }
    }

    var duration: TimeInterval { removing ? 0.38 * from : 0.48 }

    func contact(at date: Date) -> Double {
        guard duration > 0 else { return removing ? 0 : 1 }
        let t = min(1, max(0, date.timeIntervalSince(started) / duration))
        return removing ? from * (1 - t) : t
    }

    func preview(of trip: Trip) -> Trip {
        guard removing, !trip.stickers.contains(where: { $0.id == item.id }) else { return trip }
        var result = trip
        result.stickers.append(item)
        return result
    }
}

struct BookStickerPose: Equatable {
    let lift: Double
    let tilt: Double
    let twist: Double
    let spread: Double
    let opacity: Double

    var shadowRadius: Double { 0.018 + spread * 0.085 }
    var shadowDrop: Double { 0.017 + spread * 0.17 }

    static func pose(contact: Double, held: Bool = false) -> Self {
        let pressure = held ? min(contact, 0.66) : contact
        func ease(_ start: Double, _ end: Double) -> Double {
            let t = min(1, max(0, (pressure - start) / (end - start)))
            return t * t * (3 - 2 * t)
        }
        let lift = 1 - ease(0, 0.34)
        let curl = 1 - ease(0.34, 0.84)
        let edge = 1 - ease(0.70, 1)
        return Self(lift: lift, tilt: -18 * lift - 34 * curl,
                    twist: -9 * lift - 3 * curl,
                    spread: 0.6 * lift + 0.3 * curl + 0.1 * edge,
                    opacity: ease(0, 0.16))
    }
}

private struct BookStickerMotionKey: EnvironmentKey {
    static let defaultValue: BookStickerMotion? = nil
}

extension EnvironmentValues {
    var bookStickerMotion: BookStickerMotion? {
        get { self[BookStickerMotionKey.self] }
        set { self[BookStickerMotionKey.self] = newValue }
    }
}

struct BookStickerSurface: View {
    let item: Decoration
    let size: CGSize
    var selected = false
    var held = false
    @Environment(\.bookStickerMotion) private var motion

    var body: some View {
        let action = motion?.item.id == item.id ? motion : nil
        TimelineView(.animation(paused: action == nil)) { context in
            let contact = action?.contact(at: context.date) ?? 1
            let pose = BookStickerPose.pose(contact: contact, held: held)
            let unit = size.width * (item.kind.isTape ? 0.6 : 1)
            StickerArt(kind: item.kind)
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.22), radius: unit * CGFloat(pose.shadowRadius),
                        x: unit * CGFloat(pose.spread) * 0.045, y: unit * CGFloat(pose.shadowDrop))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Palette.stamp, style: StrokeStyle(lineWidth: 1.3, dash: [4, 2]))
                    }
                }
                .rotation3DEffect(.degrees(pose.tilt), axis: (1, 1, 0),
                                  anchor: .bottomLeading, perspective: 0.32)
                .rotationEffect(.degrees(pose.twist), anchor: .bottomLeading)
                .offset(x: unit * CGFloat(pose.lift) * 0.14, y: -unit * CGFloat(pose.lift) * 0.54)
                .opacity(pose.opacity)
        }
    }
}

struct BookPage: View {
    let trip: Trip
    let layout: BookLayout
    let index: Int
    var includesStickers = true
    var printPhoto: UIImage? = nil
    @Environment(\.printArtwork) private var printArtwork

    private var ink: BookInk { BookInk(trip.style) }
    private var size: CGSize { layout.leafSize }
    private var number: Int { index % 8 + 1 }
    private var contrast: Color { trip.style == .festival ? .white : ink.ink }
    private var label: String { String(format: "%02d", number) }
    private var volume: String {
        layout.sheetCount > 1 ? fmt("第 %d 册", index / 8 + 1) : trip.style.label
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            BookPaper(style: trip.style, ink: ink)
            VStack(spacing: 0) {
                content(layout.pages[index])
                Spacer(minLength: 0)
                footer
            }
            .padding(.horizontal, 12)
            .padding(.top, 11)
            .padding(.bottom, 9)
            if includesStickers {
                ForEach(trip.stickers.filter { $0.page == index + 1 }) { item in
                    let sticker = item.size(on: size)
                    Group {
                        if printArtwork {
                            StickerArt(kind: item.kind)
                                .frame(width: sticker.width, height: sticker.height)
                        } else {
                            BookStickerSurface(item: item, size: sticker)
                        }
                    }
                    .rotationEffect(.degrees(item.angle))
                    .position(item.center(on: size))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .foregroundStyle(ink.ink)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    @ViewBuilder
    private func content(_ leaf: BookLeaf) -> some View {
        switch leaf {
        case .cover:
            cover
        case .day(let i, let blocks):
            header(fmt("第 %d 天", i + 1), shortDate(trip.days[i].date, trip.zoneID))
            if blocks.isEmpty { memo } else { entries(blocks) }
        case .packing(let blocks):
            header(tr("持物清单"), String(trip.pack.count))
            entries(blocks)
        case .memory(let i, let captions):
            header(tr("这次的回忆"), String(format: "%02d", i + 1))
            memory(trip.memories[i], index: i)
            entries(captions)
        case .memo:
            header(tr("旅途随记"), volume)
            memo
        case .details(let blocks):
            header(tr("旅行札记"), volume)
            entries(blocks)
        case .settlement(let blocks):
            header(tr("结清表"), trip.currency)
            if blocks.isEmpty {
                badge(tr("已结清"))
            } else {
                entries(blocks)
                let used = blocks.reduce(CGFloat.zero) { $0 + $1.height }
                if used < 119 { badge(tr("一路顺风")) }
            }
        case .back:
            badge(tr("一路顺风"))
            memo
        }
    }

    private func header(_ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: title)
                .font(.system(size: 13, weight: .heavy, design: .serif))
            Spacer(minLength: 1)
            Text(verbatim: subtitle)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
        }
        .foregroundStyle(Color.white)
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background(ink.accent, in: RoundedRectangle(cornerRadius: trip.style == .ticket ? 3 : 7))
        .padding(.bottom, 6)
    }

    private var cover: some View {
        VStack(spacing: 3) {
            HStack {
                StickerArt(kind: .plane).frame(width: 16, height: 16)
                Text(verbatim: "FoldTrip").tracking(1.1)
                Spacer()
                Text(verbatim: volume)
            }
            .font(.system(size: 8, weight: .bold, design: .monospaced))
            .foregroundStyle(contrast)
            .frame(height: 17)
            .lineLimit(1).minimumScaleFactor(0.6)
            switch trip.style {
            case .ticket:
                snapshot
                coverTitle
                departure
            case .kraft:
                coverTitle.rotationEffect(.degrees(-2))
                snapshot
                departure
            case .grid:
                departure.frame(maxWidth: .infinity, alignment: .trailing)
                snapshot
                coverTitle.background(Color.white.opacity(0.69))
                    .overlay(alignment: .leading) {
                        Rectangle().fill(ink.accent).frame(width: 2)
                    }
            case .washi:
                coverTitle
                photo(trip.cover, width: 133, height: 133)
                    .clipShape(Circle())
                    .overlay { Circle().stroke(Color.white, lineWidth: 4) }
                    .overlay(alignment: .bottomTrailing) {
                        StickerArt(kind: .sakura).frame(width: 41, height: 41)
                    }
                    .padding(.vertical, 10)
                departure
            case .festival:
                departure
                coverTitle
                photo(trip.cover, width: size.width - 45, height: 122)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay { RoundedRectangle(cornerRadius: 18).stroke(Color.white, lineWidth: 3) }
                    .overlay(alignment: .topLeading) {
                        StickerArt(kind: .lantern).frame(width: 37, height: 41).offset(x: -10, y: -9)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        StickerArt(kind: .fireworks).frame(width: 55, height: 55).offset(x: 10, y: 10)
                    }
                    .padding(.vertical, 14)
            case .snow:
                photo(trip.cover, width: size.width - 48, height: 135)
                    .clipShape(RoundedRectangle(cornerRadius: 50))
                    .overlay { RoundedRectangle(cornerRadius: 50).stroke(Color.white, lineWidth: 7) }
                    .overlay(alignment: .bottom) {
                        StickerArt(kind: .peak).frame(width: 44, height: 44).offset(y: 10)
                    }
                    .padding(.vertical, 12)
                coverTitle
                departure
            }
        }
    }

    private var snapshot: some View {
        let width = size.width - 39
        return photo(trip.cover, width: width, height: width / 1.35)
            .padding(4)
            .background(Color.white)
            .overlay(alignment: .bottomTrailing) {
                BookPostmark(color: ink.accent, number: number)
                    .background(Circle().fill(Color.white.opacity(0.76)))
                    .offset(x: 4, y: 7)
            }
            .overlay(alignment: .top) {
                StickerArt(kind: ink.tape)
                    .frame(width: 58, height: 18)
                    .rotationEffect(.degrees(6)).offset(y: -8)
            }
            .rotationEffect(.degrees(trip.style == .kraft ? 3.2 : -2.4))
            .padding(.vertical, 12)
    }

    private var coverTitle: some View {
        Text(verbatim: trip.title)
            .font(.system(size: 19, weight: .heavy, design: trip.style == .grid ? .rounded : .serif))
            .foregroundStyle(contrast)
            .lineLimit(2).minimumScaleFactor(0.5)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 37, maxHeight: 46)
    }

    private var departure: some View {
        let dates = trip.days.first.map { shortDate($0.date, trip.zoneID) } ?? ""
        return Text(verbatim: dates + "   ·   " + durationText(trip.days.count))
            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
            .lineLimit(1).minimumScaleFactor(0.55)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .foregroundStyle(Color.white)
            .background(ink.accent, in: Capsule())
    }

    private func photo(_ data: Data?, width: CGFloat, height: CGFloat) -> some View {
        Group {
            if let printPhoto {
                Image(uiImage: printPhoto).resizable().interpolation(.high).scaledToFill()
            } else if let data {
                TripPhoto(data: data, fill: true)
            } else {
                CoverArt(scene: trip.scene)
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private func memory(_ memory: MemoryPhoto, index: Int) -> some View {
        photo(memory.photo, width: size.width - 56, height: 130)
            .padding(5).padding(.bottom, 9)
            .background(Color.white)
            .overlay {
                Rectangle().stroke(ink.ink.opacity(0.18), lineWidth: 0.55)
            }
            .overlay(alignment: .top) {
                StickerArt(kind: ink.tape)
                    .frame(width: 63, height: 20)
                    .rotationEffect(.degrees(-5))
                    .offset(y: -8)
            }
            .rotationEffect(.degrees(index.isMultiple(of: 2) ? 2.3 : -2.4))
            .padding(.vertical, 12)
    }

    private func badge(_ message: String) -> some View {
        VStack(spacing: 2) {
            StickerArt(kind: ink.mark)
                .frame(width: 58, height: 58)
                .rotationEffect(.degrees(8))
            Text(verbatim: message)
                .font(.system(size: 15, weight: .heavy, design: .serif))
                .foregroundStyle(contrast)
        }
        .frame(height: 100)
    }

    private var memo: some View {
        GeometryReader { proxy in
            ForEach(0..<max(0, Int((proxy.size.height - 3) / 16)), id: \.self) { line in
                Perforation()
                    .stroke(contrast.opacity(0.5), style: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    .frame(height: 1)
                    .padding(.horizontal, 3)
                    .offset(y: CGFloat(line + 1) * 16)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            StickerArt(kind: .postcard)
                .frame(width: 42, height: 42)
                .rotationEffect(.degrees(9))
                .padding(6)
        }
    }

    private func entries(_ blocks: [BookBlock]) -> some View {
        VStack(spacing: 0) {
            ForEach(blocks.indices, id: \.self) { i in
                let block = blocks[i]
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(block.lines.indices, id: \.self) { j in
                        let line = block.lines[j]
                        row(line)
                            .lineLimit(1).minimumScaleFactor(0.72)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: line.height)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.white.opacity(trip.style == .festival ? 0.97 : 0.78),
                            in: RoundedRectangle(cornerRadius: trip.style == .ticket ? 2 : 5))
                .overlay(alignment: .leading) {
                    if trip.style == .ticket {
                        Rectangle().fill(ink.accent).frame(width: 2)
                    }
                }
                .padding(.bottom, 3)
            }
        }
    }

    @ViewBuilder
    private func row(_ line: BookLine) -> some View {
        switch line {
        case .time(let icon, let time, let cost):
            HStack(spacing: 4) {
                Image(systemName: icon).frame(width: 10)
                Text(verbatim: time)
                Spacer(minLength: 0)
                Text(verbatim: cost)
            }
            .font(.system(size: 8.7, weight: .bold, design: .monospaced))
            .foregroundStyle(ink.accent)
        case .title(let title):
            Text(verbatim: title).font(.system(size: 11, weight: .bold))
        case .place(let place):
            HStack(spacing: 3) {
                Image(systemName: "mappin").frame(width: 8)
                Text(verbatim: place)
            }
            .foregroundStyle(ink.accent)
            .font(.system(size: 8.7, weight: .medium))
        case .note(let detail):
            Text(verbatim: detail).font(.system(size: 8.7))
        case .check(let checked, let title):
            HStack(spacing: 4) {
                Image(systemName: checked ? "checkmark.square.fill" : "square")
                    .foregroundStyle(ink.accent).frame(width: 10)
                Text(verbatim: title).strikethrough(checked)
            }
            .font(.system(size: 9.5))
        case .amount(let amount):
            Text(verbatim: amount).foregroundStyle(ink.accent)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
        }
    }

    private var footer: some View {
        VStack(spacing: 2) {
            Perforation()
                .stroke(contrast.opacity(0.75), style: StrokeStyle(lineWidth: 0.55, dash: [2, 2]))
                .frame(height: 1)
            HStack(spacing: 4) {
                Text(verbatim: "FoldTrip")
                if layout.sheetCount > 1 { Text(verbatim: volume) }
                Spacer()
                Text(verbatim: label)
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .frame(width: 19, height: 11)
                    .background(ink.accent, in: Capsule())
            }
            .font(.system(size: 7.5, weight: .medium, design: .monospaced))
            .foregroundStyle(contrast)
        }
        .frame(height: 16)
    }
}
