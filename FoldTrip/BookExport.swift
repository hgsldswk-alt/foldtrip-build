import SwiftUI
import UIKit

struct BookScale<Content: View>: View {
    let size: CGSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        Color.clear
            .aspectRatio(size.width / size.height, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let factor = min(geometry.size.width / size.width, geometry.size.height / size.height)
                    content()
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(factor, anchor: .topLeading)
                }
            }
    }
}

struct BookSheet: View {
    let trip: Trip
    let paper: Paper

    var body: some View {
        let layout = BookLayout(trip: trip, paper: paper)
        BookScale(size: paper.sheetSize) {
            BookPress(trip: trip, layout: layout, volume: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: fmt("%@ 八页拼版", paper.rawValue)))
    }
}

struct BookPress: View {
    let trip: Trip
    let layout: BookLayout
    let volume: Int
    var printPhotos: [Int: UIImage] = [:]
    private var sheet: CGSize { layout.paper.sheetSize }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Imposition.slots(in: sheet), id: \.page) { slot in
                let index = volume * 8 + slot.page - 1
                BookPage(trip: trip, layout: layout, index: index, printPhoto: printPhotos[index])
                    .rotationEffect(.degrees(slot.upsideDown ? 180 : 0))
                    .position(x: slot.frame.midX, y: slot.frame.midY)
            }
            guides
        }
        .frame(width: sheet.width, height: sheet.height)
        .background(Color.white)
        .clipped()
    }

    private var guides: some View {
        let folds = Path { path in
            for i in 1...3 {
                let x = sheet.width * CGFloat(i) / 4
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: sheet.height))
            }
            path.move(to: CGPoint(x: 0, y: sheet.height / 2))
            path.addLine(to: CGPoint(x: sheet.width, y: sheet.height / 2))
        }
        let slit = Imposition.slit(in: sheet)
        let cut = Path { path in
            path.move(to: slit.start)
            path.addLine(to: slit.end)
        }
        let red = BookInk.color(0xA53630)
        return ZStack {
            folds.stroke(Color.white, lineWidth: 1.8)
            folds.stroke(BookInk.color(0x183867), style: StrokeStyle(lineWidth: 0.75, dash: [5, 3]))
            cut.stroke(Color.white, lineWidth: 2.5)
            cut.stroke(red, lineWidth: 1.25)
            ForEach([slit.start.x, slit.end.x], id: \.self) { x in
                Circle().fill(red).frame(width: 4, height: 4).position(x: x, y: slit.start.y)
            }
            Image(systemName: "scissors")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(red)
                .padding(.horizontal, 2)
                .background(Color.white, in: Capsule())
        }
        .frame(width: sheet.width, height: sheet.height)
        .accessibilityHidden(true)
    }
}

enum BookExport {
    private static let printScale: CGFloat = 300 / 72

    private static func photos(_ trip: Trip, layout: BookLayout, volume: Int) -> [Int: UIImage]? {
        var result = [Int: UIImage]()
        let printEdge = (layout.leafSize.width - 39) * printScale
        for index in (volume * 8)..<(volume * 8 + 8) {
            let data: Data
            switch layout.pages[index] {
            case .cover:
                guard let cover = trip.cover else { continue }
                data = cover
            case .memory(let memory, _):
                data = trip.memories[memory].photo
            default: continue
            }
            guard let photo = PhotoThumbnail.decode(data, maxPixels: 4096, printEdge: printEdge) else { return nil }
            result[index] = photo
        }
        return result
    }

    static func sheetCount(_ trip: Trip, paper: Paper) -> Int {
        BookLayout(trip: trip, paper: paper).sheetCount
    }

    @MainActor
    static func pdf(_ trip: Trip, paper: Paper, onlyVolume: Int? = nil) -> Data {
        let layout = BookLayout(trip: trip, paper: paper)
        let volumes: Range<Int>
        if let onlyVolume {
            guard (0..<layout.sheetCount).contains(onlyVolume) else { return Data() }
            volumes = onlyVolume..<(onlyVolume + 1)
        } else {
            volumes = 0..<layout.sheetCount
        }
        let data = NSMutableData()
        var media = CGRect(origin: .zero, size: paper.sheetSize)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &media, nil) else { return Data() }
        var rendered = 0
        for volume in volumes {
            autoreleasepool {
                guard let photos = Self.photos(trip, layout: layout, volume: volume) else { return }
                let press = BookPress(trip: trip, layout: layout, volume: volume, printPhotos: photos)
                    .environment(\.printArtwork, true)
                    .environment(\.displayScale, printScale)
                let renderer = ImageRenderer(content: press)
                renderer.proposedSize = ProposedViewSize(paper.sheetSize)
                context.beginPDFPage(nil)
                renderer.render(rasterizationScale: printScale) { size, draw in
                    guard size.width > 0, size.height > 0 else { return }
                    context.scaleBy(x: media.width / size.width, y: media.height / size.height)
                    draw(context)
                    rendered += 1
                }
                context.endPDFPage()
            }
        }
        context.closePDF()
        return rendered == volumes.count ? data as Data : Data()
    }

    @MainActor
    static func strip(_ trip: Trip, layout: BookLayout, volume: Int) -> UIImage? {
        guard (0..<layout.sheetCount).contains(volume),
              let photos = Self.photos(trip, layout: layout, volume: volume) else { return nil }
        var leaves: [UIImage] = []
        for number in 0..<8 {
            let index = volume * 8 + number
            let page = BookPage(trip: trip, layout: layout, index: index, printPhoto: photos[index])
                .environment(\.printArtwork, true)
                .environment(\.displayScale, printScale)
            let renderer = ImageRenderer(content: page)
            renderer.scale = printScale
            renderer.isOpaque = true
            guard let leaf = renderer.uiImage else { return nil }
            leaves.append(leaf)
        }
        let leaf = layout.leafSize
        let size = CGSize(width: leaf.width + 12, height: leaf.height * 8 + 7 * 6 + 12)
        let format = UIGraphicsImageRendererFormat()
        format.scale = printScale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(BookInk.color(0xFFFDF8)).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (number, image) in leaves.enumerated() {
                image.draw(in: CGRect(x: 6, y: 6 + CGFloat(number) * (leaf.height + 6),
                                      width: leaf.width, height: leaf.height))
            }
        }
    }

    @MainActor
    static func writeImages(_ trip: Trip, paper: Paper, in folder: URL) throws -> [URL] {
        let layout = BookLayout(trip: trip, paper: paper)
        var files: [URL] = []
        for volume in 0..<layout.sheetCount {
            let url = folder.appendingPathComponent(String(format: "FoldTrip-%03d.png", volume + 1))
            try autoreleasepool {
                guard let png = strip(trip, layout: layout, volume: volume)?.pngData() else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try png.write(to: url, options: .atomic)
            }
            files.append(url)
        }
        return files
    }
}
