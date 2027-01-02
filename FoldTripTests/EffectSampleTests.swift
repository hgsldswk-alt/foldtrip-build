import XCTest
import UIKit
@testable import FoldTrip

final class EffectSampleTests: XCTestCase {
    private func keep(_ data: Data, page number: Int, _ name: String) throws {
        let source = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let page = try XCTUnwrap(CGPDFDocument(source)?.page(at: number))
        let box = page.getBoxRect(.mediaBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let size = CGSize(width: box.width, height: box.height + 20)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let cg = context.cgContext
            cg.saveGState()
            cg.translateBy(x: 0, y: box.height)
            cg.scaleBy(x: 1, y: -1)
            cg.drawPDFPage(page)
            cg.restoreGState()
            (name as NSString).draw(at: CGPoint(x: 6, y: box.height + 3),
                                    withAttributes: [.font: UIFont.boldSystemFont(ofSize: 12)])
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testPrintedSheets() throws {
        var trip = try XCTUnwrap(Demo.library().trips.first)
        let date = try XCTUnwrap(trip.days.last).date
        for i in 1...7 { trip.days.append(TripDay(date: date.addingTimeInterval(Double(i) * 86400))) }
        let all = BookExport.pdf(trip, paper: .a4)
        for volume in 0..<BookExport.sheetCount(trip, paper: .a4) {
            try keep(all, page: volume + 1, "sheet \(volume + 1) full")
            try keep(BookExport.pdf(trip, paper: .a4, onlyVolume: volume), page: 1, "sheet \(volume + 1) single")
        }
    }
}
