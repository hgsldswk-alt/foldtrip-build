import ImageIO
import SwiftUI
import UIKit

actor PhotoThumbnail {
    static let shared = PhotoThumbnail()
    private let cache = NSCache<NSData, UIImage>()

    private init() {
        cache.totalCostLimit = 24 * 1024 * 1024
    }

    func preview(_ data: Data) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let key = data as NSData
        if let image = cache.object(forKey: key) { return image }
        guard let image = Self.decode(data, maxPixels: 960),
              let cg = image.cgImage else { return nil }
        cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height + data.count)
        return image
    }

    static func decode(_ data: Data, maxPixels: Int, printEdge: CGFloat? = nil) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        var limit = maxPixels
        if let printEdge,
           let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = metadata[kCGImagePropertyPixelWidth] as? Int,
           let height = metadata[kCGImagePropertyPixelHeight] as? Int, min(width, height) > 0 {
            let ratio = CGFloat(max(width, height)) / CGFloat(min(width, height))
            limit = min(maxPixels, max(width, height), Int(ceil(printEdge * ratio)))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

struct TripPhoto: View {
    let data: Data
    let fill: Bool
    @State private var loaded: (data: Data, image: UIImage)?

    var body: some View {
        ZStack {
            if let loaded, loaded.data == data {
                if fill {
                    Color.clear.overlay {
                        Image(uiImage: loaded.image).resizable().scaledToFill()
                    }.clipped()
                } else {
                    Image(uiImage: loaded.image).resizable().scaledToFit()
                }
            } else if fill {
                Color.clear
            } else {
                Color.clear.aspectRatio(1.35, contentMode: .fit)
            }
        }
        .task(id: data) {
            guard loaded?.data != data,
                  let image = await PhotoThumbnail.shared.preview(data), !Task.isCancelled else { return }
            loaded = (data, image)
        }
        .onDisappear { loaded = nil }
    }
}
