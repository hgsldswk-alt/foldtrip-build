import SwiftUI
import UIKit

private final class ArtBundleToken: NSObject {}

enum ArtCatalog {
    static let bundle = Bundle(for: ArtBundleToken.self)

    static func image(named name: String) -> UIImage? {
        UIImage(named: name, in: bundle, compatibleWith: nil)
    }

    static func desk(_ scene: SceneArt, thumbnail: Bool) -> String {
        (thumbnail ? "DeskThumb_" : "Desk_") + scene.rawValue
    }

    static let widgetNames = ["WidgetBook", "WidgetTrain", "WidgetKraft"]

    static var allNames: [String] {
        var names = ["Kraft", "Cloth", "Seal", "OpenBook"] + widgetNames
        for scene in SceneArt.allCases {
            names.append(desk(scene, thumbnail: false))
            names.append(desk(scene, thumbnail: true))
            names.append("Scene_" + scene.rawValue)
        }
        names += LayoutStyle.allCases.map { "Paper_" + $0.rawValue }
        names += StickerKind.allCases.map { "Sticker_" + $0.rawValue }
        return names
    }
}

private struct PrintArtworkKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var printArtwork: Bool {
        get { self[PrintArtworkKey.self] }
        set { self[PrintArtworkKey.self] = newValue }
    }
}

actor ArtPreviews {
    static let shared = ArtPreviews()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    func preload(_ names: [String]) {
        for name in names {
            if Task.isCancelled { return }
            _ = preview(name)
        }
    }

    func preview(_ name: String) -> UIImage? {
        let key = name as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard !Task.isCancelled, let source = ArtCatalog.image(named: name) else { return nil }
        let limit: CGFloat
        if name.hasPrefix("Sticker_") { limit = 384 }
        else if name.hasPrefix("Paper_") || name.hasPrefix("Scene_") { limit = 900 }
        else if name == "Seal" { limit = 300 }
        else { limit = 1600 }

        let longest = max(source.size.width, source.size.height) * source.scale
        let image: UIImage
        if longest > limit {
            let factor = limit / longest * source.scale
            let size = CGSize(width: source.size.width * factor, height: source.size.height * factor)
            image = source.preparingThumbnail(of: size) ?? source
        } else {
            image = source.preparingForDisplay() ?? source
        }
        let bytes = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cache.setObject(image, forKey: key, cost: bytes)
        return image
    }
}

struct ArtImage: View {
    let name: String
    let fill: Bool
    let template: Bool
    let prepared: UIImage?
    @Environment(\.printArtwork) private var printArtwork
    @State private var loaded: (name: String, image: UIImage)?

    init(_ name: String, fill: Bool = false, template: Bool = false, prepared: UIImage? = nil) {
        self.name = name
        self.fill = fill
        self.template = template
        self.prepared = prepared
    }

    var body: some View {
        Color.clear.overlay {
            if printArtwork || ArtCatalog.widgetNames.contains(name) {
                fitted(Image(name, bundle: ArtCatalog.bundle))
            } else if let prepared {
                fitted(Image(uiImage: prepared))
            } else {
                Group {
                    if let loaded, loaded.name == name {
                        fitted(Image(uiImage: loaded.image))
                    } else {
                        Color.clear
                    }
                }
                .task(id: name) {
                    guard let image = await ArtPreviews.shared.preview(name), !Task.isCancelled else { return }
                    loaded = (name, image)
                }
            }
        }
        .clipped()
    }

    private func fitted(_ image: Image) -> some View {
        image.renderingMode(template ? .template : .original)
            .resizable().interpolation(.high)
            .aspectRatio(contentMode: fill ? .fill : .fit)
    }
}
