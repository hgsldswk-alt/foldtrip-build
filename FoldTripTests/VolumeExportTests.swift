import XCTest
import UIKit
@testable import FoldTrip

final class VolumeExportTests: XCTestCase {
    private func document(_ bytes: Data) throws -> CGPDFDocument {
        let source = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
        return try XCTUnwrap(CGPDFDocument(source))
    }

    private static let scale = 2
    private static var rowWidth: Int { Int(ceil(Paper.a4.sheetSize.width)) * scale }

    private func raster(_ document: CGPDFDocument, _ number: Int) throws -> Data {
        let page = try XCTUnwrap(document.page(at: number))
        let box = page.getBoxRect(.mediaBox)
        XCTAssertEqual(box.width, Paper.a4.sheetSize.width, accuracy: 0.01)
        XCTAssertEqual(box.height, Paper.a4.sheetSize.height, accuracy: 0.01)
        let w = Int(ceil(box.width)) * Self.scale, h = Int(ceil(box.height)) * Self.scale
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setAllowsFontSubpixelPositioning(false)
        ctx.setShouldSubpixelPositionFonts(false)
        ctx.setAllowsFontSubpixelQuantization(false)
        ctx.setShouldSubpixelQuantizeFonts(false)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        ctx.scaleBy(x: CGFloat(Self.scale), y: CGFloat(Self.scale))
        ctx.drawPDFPage(page)
        return Data(bytes: try XCTUnwrap(ctx.data), count: w * h * 4)
    }

    private func difference(_ a: Data, _ b: Data) -> String {
        guard a != b else { return "" }
        let w = Self.rowWidth
        var count = 0, peak = 0, minX = Int.max, minY = Int.max, maxX = 0, maxY = 0
        for i in 0..<min(a.count, b.count) where a[i] != b[i] {
            let x = (i / 4) % w, y = (i / 4) / w
            count += 1
            peak = max(peak, abs(Int(a[i]) - Int(b[i])))
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, y); maxY = max(maxY, y)
        }
        return "bytes \(count) peak \(peak) x \(minX)-\(maxX) y \(minY)-\(maxY) sizes \(a.count)/\(b.count)"
    }

    private func attach(_ a: Data, _ b: Data, _ name: String) {
        let w = Self.rowWidth
        let first = [UInt8](a), second = [UInt8](b)
        var marked = first
        for i in stride(from: 0, to: min(first.count, second.count), by: 4)
        where first[i] != second[i] || first[i + 1] != second[i + 1] || first[i + 2] != second[i + 2] {
            marked[i] = 255
            marked[i + 1] = 0
            marked[i + 2] = 0
        }
        let stacked = Data(first + second + marked)
        guard let provider = CGDataProvider(data: stacked as CFData),
              let image = CGImage(width: w, height: stacked.count / (w * 4), bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else { return }
        let attachment = XCTAttachment(image: UIImage(cgImage: image))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testEverySingleSheetMatchesItsOriginalIncludingPhotosAndSettlement() async throws {
        var trip = try XCTUnwrap(Demo.library().trips.first)
        let date = Date(timeIntervalSince1970: 1700000000)
        for i in 0..<7 { trip.days.append(TripDay(date: date.addingTimeInterval(Double(i) * 86400))) }
        let layout = BookLayout(trip: trip, paper: .a4)
        XCTAssertEqual(layout.sheetCount, 3)
        guard case .settlement = layout.pages.last else { return XCTFail("Expected the last settlement page") }
        let all = try document(BookExport.pdf(trip, paper: .a4))
        XCTAssertEqual(all.numberOfPages, 3)
        var distinct = Set<Data>()
        for i in 0..<3 {
            let one = try document(BookExport.pdf(trip, paper: .a4, onlyVolume: i))
            XCTAssertEqual(one.numberOfPages, 1)
            let actual = try raster(one, 1)
            let full = try raster(all, i + 1)
            if actual != full { attach(actual, full, "volume \(i) differs") }
            XCTAssertEqual(difference(actual, full), "", "volume \(i) single vs full")
            let again = try document(BookExport.pdf(trip, paper: .a4, onlyVolume: i))
            XCTAssertEqual(difference(actual, try raster(again, 1)), "", "volume \(i) repeated")
            XCTAssertTrue(distinct.insert(actual).inserted, "A volume was repeated")
        }
        trip.printSplit = false
        XCTAssertEqual(BookExport.sheetCount(trip, paper: .a4), 3)
        let middle = try document(BookExport.pdf(trip, paper: .a4, onlyVolume: 1))
        let last = try document(BookExport.pdf(trip, paper: .a4, onlyVolume: 2))
        XCTAssertEqual(try raster(middle, 1), try raster(all, 2))
        XCTAssertNotEqual(try raster(last, 1), try raster(all, 3))
    }

    @MainActor
    func testNoSilentFallbackAfterLastStickerRemoval() async throws {
        var trip = Trip(title: "Day", days: [])
        trip.stickers = [Decoration(kind: .camera, page: 9, y: 0.44, angle: -6)]
        XCTAssertEqual(BookExport.sheetCount(trip, paper: .a4), 2)
        trip.stickers.removeAll()
        for i in [-1, 1, Int.max] {
            XCTAssertTrue(BookExport.pdf(trip, paper: .a4, onlyVolume: i).isEmpty)
        }
        XCTAssertEqual(try document(BookExport.pdf(trip, paper: .letter)).numberOfPages, 1)
    }
}
