import SwiftUI

struct BookFold: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = Launch.demo == "fold" ? 2 : 0
    @State private var started = Date()

    private var stages: [(String, String)] {
        [
            (tr("折出四列"), tr("单面打印，横放纸张。左右对折后展开，再把两侧短边分别折到中线，展开。")),
            (tr("长边对折"), tr("让图案朝外，上下长边对齐折好。压实折痕，再展开成八格。")),
            (tr("剪开中缝"), tr("把左右短边重新对齐，从折痕沿红线剪到第一条竖折线。展开后，剪口只在中间两格。")),
            (tr("推成小册"), tr("图案朝外沿长边折好，把两端向中间推。剪口张成菱形后合成十字，把第 1 页翻到最前。"))
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    Text(verbatim: String(format: "%02d / 04", step + 1))
                        .font(.system(.subheadline, design: .monospaced, weight: .bold))
                        .foregroundStyle(Palette.red)
                    Spacer()
                    Button {
                        started = Date()
                    } label: {
                        Label(tr("重播"), systemImage: "arrow.counterclockwise")
                    }
                    .disabled(reduceMotion)
                }
                Text(verbatim: stages[step].0)
                    .font(.system(.largeTitle, weight: .heavy))
                animation
                HStack(spacing: 8) {
                    ForEach(stages.indices, id: \.self) { i in
                        Button { advance(to: i) } label: {
                            Capsule().fill(i == step ? Palette.stamp : Palette.muted.opacity(0.26))
                                .frame(height: 6)
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text(verbatim: stages[i].0))
                        .accessibilityAddTraits(i == step ? .isSelected : [])
                    }
                }
                Text(verbatim: stages[step].1)
                    .font(.body.weight(.medium))
                    .lineSpacing(6)
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                HStack {
                    if step > 0 {
                        Button(tr("上一步")) { advance(to: step - 1) }
                            .buttonStyle(TicketButton(fill: Palette.ocean))
                    }
                    Button(step == 3 ? tr("完成") : tr("下一步")) {
                        if step == 3 { dismiss() } else { advance(to: step + 1) }
                    }
                    .buttonStyle(TicketButton())
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(22).frame(maxWidth: 610)
            .frame(maxWidth: .infinity)
        }
        .background { KraftBackground() }
        .navigationTitle(tr("剪一刀，折三次"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var animation: some View {
        BookScale(size: CGSize(width: 326, height: 235)) {
            if reduceMotion {
                FoldSequence(pose: .resting(step: step))
            } else if Launch.demo == "fold" && step == 2 {
                FoldSequence(pose: .frame(step: step, progress: 0.62))
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let elapsed = context.date.timeIntervalSince(started)
                    FoldSequence(pose: .frame(step: step, progress: BookFoldPose.progress(elapsed: elapsed)))
                }
            }
        }
        .padding(.vertical, 8)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .top) {
            StickerArt(kind: .gridTape).frame(width: 84, height: 27)
                .rotationEffect(.degrees(-4)).offset(y: -11)
        }
        .accessibilityHidden(true)
    }

    private func advance(to next: Int) {
        started = Date()
        step = next
    }
}

enum BookFoldPose: Equatable {
    case columns(center: Double, sides: Double)
    case rows(angle: Double)
    case cut(fraction: Double, angle: Double)
    case push(angle: Double, cover: Double)
    case overview

    static func progress(elapsed: TimeInterval) -> Double {
        min(1, max(0, elapsed).truncatingRemainder(dividingBy: 4.3) / 3.5)
    }

    static func resting(step: Int) -> Self {
        step == 3 ? .overview : frame(step: step, progress: 1)
    }

    static func frame(step: Int, progress: Double) -> Self {
        let p = min(1, max(0, progress))
        func fold(_ phase: Double) -> Double {
            guard phase > 0, phase < 1 else { return 0 }
            return (1 - cos(2 * .pi * phase)) / 2
        }
        switch step {
        case 0:
            return .columns(center: 167 * fold(2 * p), sides: 153 * fold(2 * p - 1))
        case 1:
            return .rows(angle: -156 * fold(p))
        case 2:
            return .cut(fraction: p, angle: p == 1 ? 0 : sin(p * 34) * 7)
        default:
            let coverStart = 0.78
            let finish = max(0, (p - coverStart) / (1 - coverStart))
            return .push(angle: 90 * min(1, p * 1.3), cover: finish)
        }
    }
}

private struct FoldSequence: View {
    let pose: BookFoldPose
    private let sheet = CGSize(width: 280, height: 192)
    private let blue = BookInk.color(0x11264A)
    private let red = BookInk.color(0x9B3933)
    private var slots: [Imposition.Slot] { Imposition.slots(in: sheet) }

    var body: some View {
        ZStack {
            switch pose {
            case .columns(let center, let sides):
                HStack(spacing: 0) {
                    half(left: true, fold: sides)
                        .rotation3DEffect(.degrees(center), axis: (0, 1, 0),
                                          anchor: .trailing, perspective: 0.22)
                        .zIndex(1)
                    half(left: false, fold: sides)
                }
                .shadow(color: .black.opacity(0.14), radius: 4, y: 4)
            case .rows(let angle):
                VStack(spacing: 0) {
                    row(0)
                        .rotation3DEffect(.degrees(angle), axis: (1, 0, 0),
                                          anchor: .bottom, perspective: 0.3)
                        .zIndex(1)
                    row(4)
                }
                .shadow(color: .black.opacity(0.14), radius: 4, y: 4)
            case .cut(let fraction, let angle):
                slit(fraction: fraction, angle: angle)
            case .push(let angle, let cover):
                push(tilt: angle, finish: cover)
            case .overview:
                overview
            }
        }
        .frame(width: 326, height: 235)
    }

    private func half(left: Bool, fold: Double) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { column in
                let outside = column == (left ? 0 : 1)
                let index = (left ? 0 : 2) + column
                VStack(spacing: 0) {
                    cell(slots[index])
                    cell(slots[index + 4])
                }
                .rotation3DEffect(.degrees(outside ? (left ? fold : -fold) : 0),
                                  axis: (0, 1, 0), anchor: left ? .trailing : .leading, perspective: 0.22)
                .zIndex(outside ? 1 : 0)
            }
        }
    }

    private func row(_ start: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { i in cell(slots[start + i]) }
        }
    }

    private func cell(_ slot: Imposition.Slot) -> some View {
        VStack(spacing: 5) {
            if slot.page == 1 {
                CoverArt(scene: .kyoto).frame(width: 54, height: 41)
                    .rotationEffect(.degrees(-4))
            } else {
                StickerArt(kind: icon(for: slot.page)).frame(width: 34, height: 34)
            }
            Text(verbatim: String(format: "%02d", slot.page))
                .font(.system(size: 15, weight: .heavy, design: .monospaced))
                .foregroundStyle(slot.page == 1 ? red : blue)
            Capsule().fill(blue.opacity(0.23)).frame(width: 38, height: 2)
        }
        .frame(width: slot.frame.width, height: slot.frame.height)
        .background {
            let style: LayoutStyle = slot.page.isMultiple(of: 2) ? .ticket : .kraft
            BookPaper(style: style, ink: BookInk(style))
        }
        .rotationEffect(.degrees(slot.upsideDown ? 180 : 0))
        .overlay {
            Rectangle().stroke(blue.opacity(0.65), style: StrokeStyle(lineWidth: 0.7, dash: [4, 2]))
        }
        .overlay {
            Path { path in
                let w = slot.frame.width - 1, h = slot.frame.height - 1
                if case .columns = pose, slot.frame.maxX < sheet.width {
                    path.move(to: CGPoint(x: w, y: 0))
                    path.addLine(to: CGPoint(x: w, y: h))
                } else if case .rows = pose, slot.upsideDown {
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: w, y: h))
                }
            }
            .stroke(Palette.ocean, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
        }
    }

    private func icon(for page: Int) -> StickerKind {
        switch page {
        case 2: return .train
        case 3: return .torii
        case 4: return .ramen
        case 5: return .pack
        case 6: return .camera
        case 7: return .sakura
        default: return .postcard
        }
    }

    private func slit(fraction: Double, angle: Double) -> some View {
        let cut = Imposition.slit(in: sheet)
        let length = cut.end.x - cut.start.x
        let shift = length * CGFloat(fraction)
        return ZStack {
            VStack(spacing: 0) {
                row(0)
                row(4)
            }
            .shadow(color: .black.opacity(0.15), radius: 4, y: 5)
            Path { path in
                path.move(to: cut.start)
                path.addLine(to: cut.end)
            }
            .stroke(red, style: StrokeStyle(lineWidth: 2, dash: [4, 2]))
            Capsule().fill(red).frame(width: shift, height: 3)
                .position(x: cut.start.x + shift / 2, y: cut.start.y)
            ForEach([cut.start.x, cut.end.x], id: \.self) { x in
                Circle().fill(red).frame(width: 6, height: 6)
                    .position(x: x, y: cut.start.y)
            }
            Image(systemName: "scissors")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Color.white)
                .rotationEffect(.degrees(angle))
                .padding(8).background(red, in: Circle())
                .position(x: cut.start.x + shift, y: cut.start.y)
        }
        .frame(width: sheet.width, height: sheet.height)
    }

    private var edge: some View {
        ArtImage("Kraft", fill: true)
            .frame(width: 70, height: 9)
            .overlay { Rectangle().strokeBorder(blue, lineWidth: 1.4) }
    }

    private func hinges(tilt: Double) -> some View {
        let dx = CGFloat(cos(tilt * .pi / 180)) * 35
        let dy = CGFloat(sin(tilt * .pi / 180)) * 35
        return ZStack {
            edge.offset(x: -2 * dx - 35)
            edge.rotationEffect(.degrees(-tilt)).offset(x: -dx, y: -dy)
            edge.rotationEffect(.degrees(tilt)).offset(x: dx, y: -dy)
            edge.rotationEffect(.degrees(tilt)).offset(x: -dx, y: dy)
            edge.rotationEffect(.degrees(-tilt)).offset(x: dx, y: dy)
            edge.offset(x: 2 * dx + 35)
        }
        .frame(width: 280, height: 150)
        .compositingGroup()
        .shadow(color: .black.opacity(0.2), radius: 4, y: 5)
    }

    private func book(width: CGFloat, height: CGFloat) -> some View {
        DeskBook(title: tr("京都赏樱小旅行"), scene: .kyoto, thumbnail: true)
            .frame(width: height * 10 / 7, height: height)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.18), radius: 4, y: 4)
    }

    private var overview: some View {
        HStack(spacing: 4) {
            hinges(tilt: 45).scaleEffect(0.43).frame(width: 104)
            Image(systemName: "arrow.right")
            hinges(tilt: 90).scaleEffect(0.5).frame(width: 72)
            Image(systemName: "arrow.right")
            book(width: 104, height: 116)
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(Palette.red)
    }

    private func push(tilt: Double, finish: Double) -> some View {
        ZStack {
            hinges(tilt: tilt).opacity(1 - finish)
            HStack {
                Image(systemName: "arrow.right")
                Spacer()
                Image(systemName: "arrow.left")
            }
            .foregroundStyle(Palette.red).font(.system(size: 24, weight: .bold))
            .frame(width: 320 - CGFloat(tilt / 90) * 120)
            .opacity(1 - finish)
            book(width: 260, height: 182)
                .rotation3DEffect(.degrees(-88 * (1 - finish)), axis: (0, 1, 0),
                                  anchor: .leading, perspective: 0.25)
                .scaleEffect(0.45 + 0.55 * finish)
                .offset(x: CGFloat(58 * (1 - finish)))
                .opacity(finish)
        }
    }
}
