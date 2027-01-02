import SwiftUI

struct RestoreCard: View {
    let request: TripStore.RestoreRequest
    let currentCount: Int
    let expired: Bool
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                contents
                ScrollView { contents }
            }
            .frame(maxWidth: 432)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 15, y: 8)
            .padding(16)
        }
        .foregroundStyle(Palette.ink)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, cancel)
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(tr("恢复备份"), systemImage: "clock.arrow.circlepath")
                .font(.title2.bold()).foregroundStyle(Palette.blue)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: request.filename)
                .font(.subheadline).foregroundStyle(Palette.muted)
                .lineLimit(2).truncationMode(.middle).accessibilityIdentifier("restoreFile")
            VStack(alignment: .leading, spacing: 8) {
                Text(fmt("当前旅册：%lld · 备份旅册：%lld", Int64(currentCount),
                         Int64(request.backup.trips.count)))
                    .font(.headline).accessibilityIdentifier("restoreCounts")
                if request.backup.trips.isEmpty {
                    Text(tr("备份中没有旅册。恢复后，书架将清空。"))
                        .font(.body.bold()).foregroundStyle(Palette.red)
                } else {
                    ForEach(request.backup.trips.prefix(3)) { book in
                        Label { Text(verbatim: book.title).lineLimit(2) } icon: {
                            Image(systemName: "book.closed").foregroundStyle(Palette.blue)
                        }
                    }
                    if request.backup.trips.count > 3 {
                        Text(fmt("另有 %lld 本旅册", Int64(request.backup.trips.count - 3)))
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(Palette.paper, in: RoundedRectangle(cornerRadius: 12))
            if request.skippedFile {
                Text(tr("另一个文件未打开。处理完这份备份后，请重新打开那个文件。"))
                    .font(.callout).foregroundStyle(Palette.red).accessibilityIdentifier("restoreBusy")
            }
            if expired {
                Text(tr("旅册或设置已更改。请重新选择备份。"))
                    .font(.body.bold()).foregroundStyle(Palette.red).accessibilityIdentifier("restoreExpired")
            } else {
                Text(tr("恢复将替换当前所有旅册和设置。"))
                    .font(.body.bold()).foregroundStyle(Palette.red)
            }
            Button(expired ? tr("好") : tr("取消"), role: .cancel, action: cancel)
                .buttonStyle(TicketButton(fill: Palette.ocean)).accessibilityIdentifier("restoreCancel")
            if !expired {
                Button(tr("恢复备份"), role: .destructive, action: confirm)
                    .buttonStyle(TicketButton()).accessibilityIdentifier("restoreConfirm")
            }
        }
        .padding(20)
    }
}

struct SkippedFileCard: View {
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.52).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                message
                ScrollView { message }
            }
            .frame(maxWidth: 400).paperCard().padding(16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, dismiss)
    }

    private var message: some View {
        VStack(spacing: 15) {
            Text(tr("收到文件时，另一个窗口正在确认恢复。这份文件未打开，请重新打开。"))
                .font(.headline).foregroundStyle(Palette.ink).accessibilityIdentifier("restoreElsewhere")
            Button(tr("好"), action: dismiss).buttonStyle(TicketButton(fill: Palette.ocean))
        }
    }
}
