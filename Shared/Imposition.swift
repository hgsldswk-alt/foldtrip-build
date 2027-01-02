import Foundation

enum Imposition {
    struct Slot: Equatable {
        let page: Int
        let upsideDown: Bool
        let frame: CGRect
    }

    static func leafSize(in sheet: CGSize) -> CGSize {
        CGSize(width: sheet.width / 4, height: sheet.height / 2)
    }

    static func slots(in sheet: CGSize) -> [Slot] {
        let leaf = leafSize(in: sheet)
        return [5, 4, 3, 2, 6, 7, 8, 1].enumerated().map { index, page in
            let rect = CGRect(x: CGFloat(index % 4) * leaf.width,
                              y: CGFloat(index / 4) * leaf.height,
                              width: leaf.width, height: leaf.height)
            return Slot(page: page, upsideDown: index < 4, frame: rect)
        }
    }

    static func slit(in sheet: CGSize) -> (start: CGPoint, end: CGPoint) {
        let y = sheet.height / 2
        return (CGPoint(x: sheet.width / 4, y: y), CGPoint(x: sheet.width * 3 / 4, y: y))
    }
}
