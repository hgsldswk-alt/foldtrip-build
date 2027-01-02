import SwiftUI

struct CoverArt: View {
    let scene: SceneArt

    var body: some View {
        ArtImage("Scene_" + scene.rawValue, fill: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: scene.label))
            .accessibilityAddTraits(.isImage)
    }
}

struct StickerArt: View {
    let kind: StickerKind

    var body: some View {
        ArtImage("Sticker_" + kind.rawValue)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: kind.label))
            .accessibilityAddTraits(.isImage)
    }
}

struct EmptyArt: View {
    var body: some View {
        ArtImage("OpenBook", fill: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: tr("摊开的旅册和铅笔")))
            .accessibilityAddTraits(.isImage)
    }
}
