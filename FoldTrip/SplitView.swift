import SwiftUI

private enum SplitSheet: Identifiable {
    case people
    case bill(Expense?)

    var id: String {
        switch self {
        case .people: return "people"
        case .bill(let expense): return expense?.id.uuidString ?? "new"
        }
    }
}

struct SplitView: View {
    @Binding var trip: Trip
    @State private var sheet: SplitSheet?

    private var total: Int { trip.expenses.reduce(0) { $0 + $1.cents } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ledger
                if !trip.expenses.isEmpty {
                    settlement
                    receipts
                } else {
                    Label(tr("先添加同行人，再记下谁付钱、谁分摊。"), systemImage: "pencil.line")
                        .font(.callout).foregroundStyle(Palette.ink)
                }
            }
            .frame(maxWidth: 660).padding(16).frame(maxWidth: .infinity)
        }
        .background { KraftBackground() }
        .navigationTitle(tr("旅行分账")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheet) { route in
            switch route {
            case .people:
                SplitPeople(trip: $trip)
            case .bill(let original):
                SplitEditor(trip: $trip, original: original)
            }
        }
    }

    private var ledger: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("共同开销")).font(.headline).foregroundStyle(Palette.muted)
                    Text(money(total, trip.currency))
                        .font(.largeTitle.bold().monospacedDigit())
                        .minimumScaleFactor(0.6).lineLimit(1).foregroundStyle(Palette.ink)
                }
                Spacer(minLength: 2)
                StickerArt(kind: .notebook).frame(width: 74, height: 74)
                    .rotationEffect(.degrees(8)).accessibilityHidden(true)
            }
            Stitch()
            Button {
                sheet = .people
            } label: {
                HStack {
                    Image(systemName: "person.2.fill")
                    Text(trip.people.isEmpty ? tr("添加同行人") : trip.people.map(\.name).joined(separator: " · "))
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(.headline).foregroundStyle(Palette.blue).frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityHint(tr("管理同行人")).accessibilityIdentifier("splitPeople")
            if trip.people.count >= 2 {
                Button {
                    sheet = .bill(nil)
                } label: {
                    Label(tr("记一笔"), systemImage: "plus")
                }
                .buttonStyle(TicketButton()).accessibilityIdentifier("splitAdd")
            }
        }
        .paperCard()
    }

    private var settlement: some View {
        let payments = Settlement.solve(trip)
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(tr("结清表")).font(.title2.bold()).foregroundStyle(Palette.ink)
                Spacer()
                Text(payments.isEmpty ? tr("无需转账") : fmt("最少 %d 笔", payments.count))
                    .font(.subheadline.bold()).foregroundStyle(Palette.red)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Palette.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
            }
            ForEach(payments.indices, id: \.self) { i in
                let payment = payments[i]
                HStack(spacing: 8) {
                    Text(fmt("%@ 转给 %@", payment.from, payment.to))
                        .font(.headline).foregroundStyle(Palette.ink)
                    Spacer(minLength: 0)
                    Text(money(payment.cents, trip.currency))
                        .font(.headline.monospacedDigit()).foregroundStyle(Palette.blue)
                        .lineLimit(1).minimumScaleFactor(0.65).layoutPriority(1)
                }
                .accessibilityElement(children: .combine)
                Stitch()
            }
            Toggle(tr("把结清表印在封底"), isOn: $trip.printSplit)
                .tint(Palette.ocean).accessibilityIdentifier("printSplit")
        }
        .paperCard()
    }

    private var receipts: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("开销明细")).font(.headline).foregroundStyle(Palette.ink)
            ForEach(trip.expenses.reversed()) { expense in
                Stitch()
                Button {
                    sheet = .bill(expense)
                } label: {
                    receipt(expense)
                }
                .buttonStyle(.plain)
            }
        }
        .paperCard()
    }

    private func receipt(_ bill: Expense) -> some View {
        let payer = trip.people.first(where: { $0.id == bill.payer })?.name ?? ""
        let participants = bill.participants.compactMap { id in trip.people.first { $0.id == id }?.name }
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(bill.title).font(.headline)
                Spacer()
                Text(money(bill.cents, trip.currency)).font(.headline.monospacedDigit())
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Palette.muted)
            }
            .foregroundStyle(Palette.ink)
            Text(fmt("%@ 付款 · %@ 分摊", payer, participants.joined(separator: " / ")))
                .font(.subheadline).foregroundStyle(Palette.muted)
        }
        .multilineTextAlignment(.leading).contentShape(Rectangle())
    }
}
