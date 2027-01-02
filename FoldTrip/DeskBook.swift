import SwiftUI

struct DeskBook: View {
    let title: String
    let scene: SceneArt
    let thumbnail: Bool
    private var cover: Data?

    init(trip: Trip, thumbnail: Bool) {
        self.init(title: trip.title, scene: trip.scene, thumbnail: thumbnail)
        cover = trip.cover
    }

    init(title: String, scene: SceneArt, thumbnail: Bool) {
        self.title = title
        self.scene = scene
        self.thumbnail = thumbnail
    }

    var body: some View {
        Color.clear.aspectRatio(10.0 / 7, contentMode: .fit)
            .overlay {
                if let cover {
                    TripPhoto(data: cover, fill: true)
                } else {
                    ArtImage(ArtCatalog.desk(scene, thumbnail: thumbnail), fill: true)
                    GeometryReader { proxy in
                        let size = proxy.size
                        BookSpineTitle(title: title, scene: scene,
                                       width: size.width * 0.074, height: size.height * 0.405)
                            .rotationEffect(.degrees(-18))
                            .position(x: size.width * 0.5, y: size.height * 0.427)
                    }
                }
            }
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityAddTraits(.isImage)
    }
}

private struct BookSpineTitle: View {
    let title: String
    let scene: SceneArt
    let width: CGFloat
    let height: CGFloat

    private var ink: Color {
        scene == .kyoto ? Color(red: 0.53, green: 0.21, blue: 0.19)
                         : Color(red: 0.10, green: 0.18, blue: 0.32)
    }

    var body: some View {
        let name = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        Group {
            if name.unicodeScalars.contains(where: Self.isEastAsian) {
                columns(name.filter { !$0.isWhitespace })
            } else {
                Text(verbatim: name)
                    .font(.system(size: width * 0.77, weight: .bold, design: .serif))
                    .lineLimit(1).minimumScaleFactor(0.48)
                    .frame(width: height, height: width)
                    .rotationEffect(.degrees(90))
            }
        }
        .foregroundStyle(ink)
        .frame(width: width, height: height)
        .clipped()
    }

    private static func isEastAsian(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x3400...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF, 0x20000...0x323AF:
            return true
        default: return false
        }
    }

    private func columns(_ name: String) -> some View {
        let glyphs = Array(name.count > 18 ? String(name.prefix(17)) + "…" : name)
        let count = glyphs.count > 10 ? 2 : 1
        let rows = max(1, (glyphs.count + count - 1) / count)
        let pitch = min(width / CGFloat(count), height / CGFloat(rows))
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(0..<rows, id: \.self) { row in
                        let index = (count - column - 1) * rows + row
                        Text(verbatim: index < glyphs.count ? String(glyphs[index]) : " ")
                            .font(.system(size: pitch * 0.96, weight: .bold))
                            .fixedSize()
                            .frame(width: pitch, height: pitch)
                    }
                }
            }
        }
    }
}

struct CoverImage: View {
    let trip: Trip

    var body: some View {
        if let bytes = trip.cover {
            TripPhoto(data: bytes, fill: true)
        } else {
            CoverArt(scene: trip.scene)
        }
    }
}
