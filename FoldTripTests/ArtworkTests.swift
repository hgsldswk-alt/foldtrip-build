import XCTest
import UIKit
@testable import FoldTrip

final class ArtworkTests: XCTestCase {
    @MainActor
    func testEveryImagesetLoadsFromTheAppBundle() async {
        let names = ArtCatalog.allNames
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertEqual(names.count, 74)
        for name in names {
            autoreleasepool {
                guard let image = ArtCatalog.image(named: name), let pixels = image.cgImage else {
                    XCTFail("Missing or unreadable imageset: \(name)")
                    return
                }
                let edge = max(pixels.width, pixels.height)
                if name.hasPrefix("Desk_") || name.hasPrefix("DeskThumb_") {
                    XCTAssertEqual(pixels.width * 7, pixels.height * 10, name)
                } else if name.hasPrefix("Paper_") {
                    for paper in Paper.allCases {
                        let leaf = Imposition.leafSize(in: paper.sheetSize)
                        XCTAssertGreaterThanOrEqual(pixels.width, Int(ceil(leaf.width * 300 / 72)), name)
                        XCTAssertGreaterThanOrEqual(pixels.height, Int(ceil(leaf.height * 300 / 72)), name)
                    }
                } else if name.hasPrefix("Sticker_"),
                          let kind = StickerKind(rawValue: String(name.dropFirst("Sticker_".count))) {
                    let item = Decoration(kind: kind, page: 1, scale: 2.65)
                    let width = item.size(on: Imposition.leafSize(in: Paper.a4.sheetSize)).width
                    XCTAssertGreaterThanOrEqual(edge, Int(ceil(width * 300 / 72)), name)
                } else if ArtCatalog.widgetNames.contains(name) {
                    XCTAssertLessThanOrEqual(edge, name == "WidgetTrain" ? 108 : 512, name)
                }
            }
        }
    }
}
