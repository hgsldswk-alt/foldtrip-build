import SwiftUI

struct StopForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Stop
    @State private var cost: String
    @State private var stale = false
    let currency: String
    let save: (Stop) -> Bool

    init(stop: Stop, currency: String, save: @escaping (Stop) -> Bool) {
        _draft = State(initialValue: stop)
        _cost = State(initialValue: stop.cents == 0 ? "" : String(format: "%.2f", Double(stop.cents) / 100))
        self.currency = currency
        self.save = save
    }

    private var cents: Int? { cost.isEmpty ? 0 : Settlement.parseAmount(cost) }

    private func time(_ key: WritableKeyPath<Stop, Int?>) -> Binding<Date> {
        let calendar = Journey.calendar("GMT")
        let base = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        return Binding(get: {
            Journey.at(draft[keyPath: key] ?? 0, on: base, in: calendar) ?? base
        }, set: {
            draft[keyPath: key] = calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
        })
    }

    var body: some View {
        Form {
            Section {
                TextField(tr("行程标题"), text: $draft.title, axis: .vertical).accessibilityIdentifier("stopTitle")
                TextField(tr("地点"), text: $draft.place, axis: .vertical)
                Picker(tr("交通与活动"), selection: $draft.transport) {
                    ForEach(Transport.allCases, id: \.self) { type in
                        Label(type.label, systemImage: type.symbol).tag(type)
                    }
                }
                Toggle(tr("指定时间"), isOn: Binding(get: { draft.minute != nil }, set: { enabled in
                    draft.minute = enabled ? 540 : nil
                    if !enabled { draft.endMinute = nil }
                }))
                if draft.minute != nil {
                    DatePicker(tr("开始时间"), selection: time(\.minute), displayedComponents: .hourAndMinute)
                    Toggle(tr("设置结束时间"), isOn: Binding(get: { draft.endMinute != nil }, set: { enabled in
                        draft.endMinute = enabled ? ((draft.minute ?? 0) + 60) % 1440 : nil
                    }))
                    if draft.endMinute != nil {
                        DatePicker(tr("结束时间"), selection: time(\.endMinute), displayedComponents: .hourAndMinute)
                    }
                }
            }.listRowBackground(Palette.card)
            Section {
                HStack {
                    Text(currency)
                    TextField(tr("花费"), text: $cost).keyboardType(.decimalPad)
                }
                if cents == nil { Text(tr("请填写有效金额")).foregroundStyle(Palette.red).font(.footnote) }
                TextField(tr("备注"), text: $draft.note, axis: .vertical).lineLimit(3...12)
            }.listRowBackground(Palette.card)
        }
        .environment(\.timeZone, Journey.calendar("GMT").timeZone)
        .scrollContentBackground(.hidden).background { KraftBackground() }
        .navigationTitle(tr("行程详情")).navigationBarTitleDisplayMode(.inline)
        .alert(tr("提示"), isPresented: $stale) {
            Button(tr("好"), role: .cancel) {}
        } message: {
            Text(tr("行程已更改或删除，操作未生效。请重新核对。"))
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("保存")) {
                    draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft.cents = cents ?? 0
                    guard save(draft) else { stale = true; return }
                    dismiss()
                }.disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || cents == nil)
                    .accessibilityIdentifier("saveStop")
            }
        }
    }
}
