import SwiftUI
import UIKit

private final class LocalizationToken: NSObject {}

func tr(_ key: String) -> String {
    NSLocalizedString(key, bundle: Bundle(for: LocalizationToken.self), comment: "")
}

func fmt(_ key: String, _ args: CVarArg...) -> String {
    String(format: tr(key), locale: Locale.current, arguments: args)
}

func clockText(_ minute: Int) -> String {
    String(format: "%02d:%02d", minute / 60, minute % 60)
}

func money(_ cents: Int, _ currency: String) -> String {
    let amount = Double(cents) / 100
    return amount.formatted(.currency(code: currency).precision(.fractionLength(cents % 100 == 0 ? 0 : 2)))
}

func durationText(_ count: Int) -> String {
    count == 1 ? tr("1 天") : fmt("%d 天", count)
}

func shortDate(_ date: Date, _ zoneID: String, weekday: Bool = true) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Journey.calendar(zoneID)
    formatter.timeZone = formatter.calendar.timeZone
    formatter.setLocalizedDateFormatFromTemplate(weekday ? "MMMdEEE" : "MMMd")
    return formatter.string(from: date)
}

enum Palette {
    private static func pair(_ day: UInt32, _ night: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let paper = pair(0xF4E7D4, 0x101B2C)
    static let kraft = pair(0xE2BE9B, 0x101B2C)
    static let card = pair(0xFFFEFC, 0x213149)
    static let ink = pair(0x0C1E40, 0xFFF6E7)
    static let muted = pair(0x50473F, 0xCBD3DE)
    static let red = pair(0x81251E, 0xFFA799)
    static let blue = pair(0x183867, 0xA9D5FF)
    static let gold = pair(0xE6AC49, 0xF8C575)
    static let midnight = pair(0x0D2041, 0x0D1A2D)
    static let stamp = pair(0xAD3B34, 0xA63830)
    static let seal = pair(0x9D3933, 0xFFA092)
    static let ocean = pair(0x233F6A, 0x2B4D78)
    static let forest = pair(0x386557, 0x326655)
    static let fills = [stamp, ocean, forest]
    static let links = [red, blue, pair(0x244B41, 0x9BDBC1)]
    static var names: [String] { [tr("邮戳红"), tr("旅行蓝"), tr("松林绿")] }
}

struct KraftBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Palette.kraft
            .overlay {
                ArtImage("Kraft", fill: true)
                    .opacity(scheme == .dark ? 0.09 : 1)
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

extension View {
    func paperCard() -> some View {
        padding(16)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Color.black.opacity(0.14), radius: 6, y: 4)
    }
}

struct TicketButton: ButtonStyle {
    var fill: Color = Palette.stamp
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).multilineTextAlignment(.center)
            .padding(.horizontal, compact ? 6 : 12)
            .padding(.vertical, compact ? 7 : 12)
            .frame(maxWidth: .infinity, minHeight: compact ? 44 : 50)
            .foregroundStyle(Color.white)
            .background {
                fill.overlay { ArtImage("Cloth", fill: true).blendMode(.multiply) }
                    .compositingGroup()
                    .clipShape(RoundedRectangle(cornerRadius: compact ? 8 : 12, style: .continuous))
                    .shadow(color: Color.black.opacity(0.22), radius: 3.5, y: 4)
            }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct Perforation: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

struct Stitch: View {
    var body: some View {
        Perforation().stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(Palette.muted.opacity(0.38)).frame(height: 1).accessibilityHidden(true)
    }
}
