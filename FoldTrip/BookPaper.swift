import SwiftUI
import UIKit

struct BookInk {
    let stock: Color
    let ink: Color
    let accent: Color
    let tape: StickerKind
    let mark: StickerKind

    init(_ style: LayoutStyle) {
        let colors: (Int, Int, Int, StickerKind, StickerKind)
        switch style {
        case .ticket: colors = (0xFCF5E8, 0x11264A, 0xA53630, .tape, .train)
        case .kraft: colors = (0xE2C190, 0x4E3624, 0x92361C, .goldTape, .suitcase)
        case .washi: colors = (0xFFF5E9, 0x5D3145, 0xA43554, .flowerTape, .sakura)
        case .grid: colors = (0xF1F6EA, 0x1B4E58, 0x176564, .gridTape, .notebook)
        case .festival: colors = (0x212E4A, 0x192D4F, 0xB42829, .tape, .fireworks)
        case .snow: colors = (0xDBEBF4, 0x1D3A57, 0x265E89, .gridTape, .peak)
        }
        stock = Self.color(colors.0)
        ink = Self.color(colors.1)
        accent = Self.color(colors.2)
        tape = colors.3
        mark = colors.4
    }

    static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
}

struct BookPaperTexture {
    let style: LayoutStyle
    let image: UIImage

    @MainActor
    static func load(_ style: LayoutStyle) async -> Self? {
        guard let image = await ArtPreviews.shared.preview("Paper_" + style.rawValue) else { return nil }
        return Self(style: style, image: image)
    }
}

struct BookPaperPreview {
    let current: BookPaperTexture
    var previous: BookPaperTexture?
    let started: Date

    var blendStart: Date? { previous == nil ? nil : started }
}

struct BookPaperPose: Equatable {
    static let duration: TimeInterval = 0.36
    let blend: Double
    let angle: Double
    let inset: Double

    static func pose(elapsed: TimeInterval) -> Self {
        let t = min(1, max(0, elapsed / duration))
        let slide = max(0, 1 - t / 0.55)
        let settle = max(0, (t - 0.25) / 0.75)
        return Self(blend: t * t * (3 - 2 * t),
                    angle: -10 * (1 - settle) * (1 - settle), inset: 0.045 * slide * slide)
    }
}

private struct BookPaperPreviewKey: EnvironmentKey {
    static let defaultValue: BookPaperPreview? = nil
}

extension EnvironmentValues {
    var bookPaperPreview: BookPaperPreview? {
        get { self[BookPaperPreviewKey.self] }
        set { self[BookPaperPreviewKey.self] = newValue }
    }
}

struct BookPaper: View {
    let style: LayoutStyle
    let ink: BookInk
    @Environment(\.bookPaperPreview) private var preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.printArtwork) private var printArtwork

    var body: some View {
        Group {
            if !printArtwork, let preview, preview.current.style == style {
                if !reduceMotion, let previous = preview.previous {
                    texture(previous).overlay {
                        GeometryReader { proxy in
                            TimelineView(.animation) { context in
                                let elapsed = context.date.timeIntervalSince(preview.started)
                                let pose = BookPaperPose.pose(elapsed: elapsed)
                                texture(preview.current)
                                    .rotation3DEffect(.degrees(pose.angle), axis: (0, 1, 0),
                                                      anchor: .leading, perspective: 0.18)
                                    .offset(x: proxy.size.width * CGFloat(pose.inset))
                                    .opacity(pose.blend)
                            }
                        }
                    }
                    .clipped()
                } else {
                    texture(preview.current)
                }
            } else {
                ArtImage("Paper_" + style.rawValue, fill: true)
            }
        }
        .background(ink.stock)
        .accessibilityHidden(true)
    }

    private func texture(_ paper: BookPaperTexture) -> some View {
        ArtImage("Paper_" + paper.style.rawValue, fill: true, prepared: paper.image)
    }
}

struct BookPostmark: View {
    let color: Color
    let number: Int

    var body: some View {
        ArtImage("Seal", template: true)
            .overlay {
                Text(verbatim: String(format: "%02d", number))
                    .font(.system(size: 14, weight: .heavy, design: .monospaced))
            }
            .foregroundStyle(color)
            .frame(width: 36, height: 36)
            .rotationEffect(.degrees(-13))
            .accessibilityHidden(true)
    }
}
