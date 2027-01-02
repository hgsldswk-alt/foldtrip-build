import SwiftUI

struct PasteView: View {
    @Binding var trip: Trip
    @Environment(\.dismiss) private var dismiss
    @State private var source = Launch.demo == "paste" ? PasteView.sample : ""
    @State private var preview: [TripDay] = []
    @State private var parsed = ""
    @FocusState private var focused: Bool
    @ScaledMetric private var editorHeight: CGFloat = 136

    private static var sample: String {
        [
            tr("4月3日 岚山"), tr("９時半 嵯峨岚山站集合"), tr("10:00〜11:00 竹林小径"),
            tr("记得带相机和备用电池"), tr("13:30 渡月桥边吃午餐"),
            tr("第 2 天"), tr("8:00 祇园晨间散步")
        ].joined(separator: "\n")
    }

    private var count: Int { preview.reduce(0) { $0 + $1.stops.count } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                editor
                if !preview.isEmpty {
                    Label(fmt("认出 %d 项", count), systemImage: "checkmark.seal.fill")
                        .font(.title2.bold()).foregroundStyle(Palette.blue)
                        .accessibilityIdentifier("pasteCount")
                    ForEach(preview) { day in
                        Text(shortDate(day.date, trip.zoneID))
                            .font(.headline).foregroundStyle(Palette.ink)
                        ForEach(Array(day.stops.enumerated()), id: \.element.id) { index, stop in
                            PasteCard(stop: stop, index: index)
                        }
                    }
                }
            }
            .frame(maxWidth: 660).padding(16).frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            if !preview.isEmpty {
                Button {
                    guard source == parsed else { return }
                    trip.days = PasteParser.merge(preview, into: trip.days, calendar: trip.calendar)
                    dismiss()
                } label: {
                    Label(fmt("写入 %d 项行程", count), systemImage: "text.badge.plus")
                }
                .buttonStyle(TicketButton(fill: Palette.ocean))
                .opacity(source == parsed ? 1 : 0.55)
                .disabled(source != parsed).accessibilityIdentifier("pasteConfirm")
                .frame(maxWidth: 660).padding(.horizontal).padding(.vertical, 10)
                .frame(maxWidth: .infinity).background(.regularMaterial)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background { KraftBackground() }
        .navigationTitle(tr("粘贴成行程"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if focused { Button(tr("完成")) { focused = false } }
            }
        }
        .task(id: source) {
            let text = source
            if !text.isEmpty && Launch.demo != "paste" { try? await Task.sleep(nanoseconds: 180_000_000) }
            guard !Task.isCancelled else { return }
            preview = PasteParser.parse(text, start: trip.start, calendar: trip.calendar)
            parsed = text
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StickerArt(kind: .letter).frame(width: 48, height: 48)
                    .rotationEffect(.degrees(-8)).accessibilityHidden(true)
                Text(tr("聊天里的计划")).font(.headline)
                Spacer(minLength: 0)
                PasteButton(payloadType: String.self) { strings in
                    source = strings.joined(separator: "\n")
                    focused = false
                }
                .buttonStyle(.borderedProminent).tint(Palette.stamp).foregroundStyle(.white)
            }
            ZStack(alignment: .topLeading) {
                if source.isEmpty {
                    Text(tr("粘贴整段对话，或在这里输入…"))
                        .foregroundStyle(Palette.muted).padding(.horizontal, 11).padding(.top, 14)
                        .accessibilityHidden(true)
                }
                TextEditor(text: $source).focused($focused)
                    .scrollContentBackground(.hidden)
                    .padding(6).frame(height: editorHeight)
                    .accessibilityLabel(tr("行程原文")).accessibilityIdentifier("pasteSource")
            }
            .background(Palette.paper.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
            HStack(alignment: .firstTextBaseline) {
                Text(tr("未识别的行会保留在备注里。"))
                    .font(.footnote).foregroundStyle(Palette.muted)
                Spacer(minLength: 2)
                if source.isEmpty {
                    Button(tr("试试示例")) { source = Self.sample }
                }
            }
        }
        .foregroundStyle(Palette.ink).tint(Palette.blue).paperCard()
    }
}

private struct PasteCard: View {
    let stop: Stop
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(stop.timeText).font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(Palette.blue).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                Text(stop.title).font(.headline).foregroundStyle(Palette.ink)
                if !stop.note.isEmpty {
                    Text(stop.note).font(.subheadline).foregroundStyle(Palette.muted)
                }
            }
            Spacer(minLength: 0)
        }
        .paperCard().accessibilityElement(children: .combine)
        .opacity(landed || reduceMotion ? 1 : 0).offset(y: landed || reduceMotion ? 0 : -16)
        .onAppear {
            if reduceMotion || Launch.demo == "paste" {
                landed = true
            } else {
                withAnimation(.spring(duration: 0.36, bounce: 0.24).delay(Double(min(index, 6)) * 0.065)) {
                    landed = true
                }
            }
        }
    }
}
