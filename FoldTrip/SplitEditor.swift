import SwiftUI

struct SplitPeople: View {
    @Binding var trip: Trip
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var editing: UUID?
    @FocusState private var focused: Bool

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool {
        trip.people.contains { $0.id != editing && $0.name.lowercased() == clean.lowercased() }
    }
    private var full: Bool { trip.people.count >= Settlement.maxPeople && editing == nil }
    private var canSave: Bool { !full && !clean.isEmpty && clean.count <= 30 && !duplicate }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("同行人姓名"), text: $name)
                        .focused($focused).submitLabel(.done).onSubmit { save() }
                        .accessibilityIdentifier("splitName")
                    if full {
                        Text(fmt("每本旅册最多 %d 位同行人。", Settlement.maxPeople)).foregroundStyle(Palette.muted)
                    } else if duplicate {
                        Text(tr("已有同名同行人。")).foregroundStyle(Palette.red)
                    } else if clean.count > 30 {
                        Text(tr("姓名最多 30 个字。")).foregroundStyle(Palette.red)
                    }
                    Button(editing == nil ? tr("添加同行人") : tr("保存姓名"), action: save)
                        .disabled(!canSave).accessibilityIdentifier("splitSavePerson")
                    if editing != nil {
                        Button(tr("取消改名")) { name = ""; editing = nil }
                    }
                }
                .listRowBackground(Palette.card)
                Section {
                    ForEach(trip.people) { person in
                        HStack {
                            Text(person.name)
                            Spacer()
                            Menu {
                                Button(tr("改名")) { name = person.name; editing = person.id; focused = true }
                                Button(tr("删除"), role: .destructive) {
                                    if editing == person.id { name = ""; editing = nil }
                                    trip.people.removeAll { $0.id == person.id }
                                }
                                .disabled(used(person.id))
                            } label: {
                                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel(fmt("管理同行人 %@", person.name))
                        }
                    }
                } footer: {
                    Text(tr("已有账目的同行人需先移除相关账目才能删除。"))
                }
                .listRowBackground(Palette.card)
            }
            .scrollContentBackground(.hidden).background { KraftBackground() }
            .navigationTitle(tr("同行人")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("完成")) {
                        if canSave { save() }
                        dismiss()
                    }
                    .disabled(!clean.isEmpty && !canSave)
                }
            }
        }
    }

    private func used(_ id: UUID) -> Bool {
        trip.expenses.contains { $0.payer == id || $0.participants.contains(id) }
    }

    private func save() {
        guard canSave else { return }
        if let id = editing {
            if let i = trip.people.firstIndex(where: { $0.id == id }) { trip.people[i].name = clean }
        } else {
            trip.people.append(Person(name: clean))
        }
        editing = nil
        name = ""
    }
}

struct SplitEditor: View {
    @Binding var trip: Trip
    let original: Expense?
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var amount: String
    @State private var payer: UUID
    @State private var chosen: Set<UUID>
    @State private var deleting = false

    init(trip: Binding<Trip>, original: Expense?) {
        _trip = trip
        self.original = original
        let people = trip.wrappedValue.people
        let cost = original.map { String(format: "%lld.%02lld", Int64($0.cents / 100), Int64($0.cents % 100)) } ?? ""
        _title = State(initialValue: original?.title ?? "")
        _amount = State(initialValue: cost)
        _payer = State(initialValue: original?.payer ?? people.first?.id ?? UUID())
        _chosen = State(initialValue: Set(original?.participants ?? people.map(\.id)))
    }

    private var clean: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var cents: Int { Settlement.parseAmount(amount) ?? 0 }
    private var canSave: Bool { !clean.isEmpty && cents > 0 && !chosen.isEmpty }
    private var participants: [UUID] {
        let order = original?.participants ?? []
        return order.filter { chosen.contains($0) }
            + trip.people.map(\.id).filter { !order.contains($0) && chosen.contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("开销名称"), text: $title).accessibilityIdentifier("billTitle")
                    HStack {
                        Text(trip.currency).foregroundStyle(Palette.muted)
                        TextField(tr("金额"), text: $amount)
                            .keyboardType(.decimalPad).accessibilityIdentifier("billAmount")
                    }
                    if !amount.isEmpty && cents == 0 {
                        Text(tr("输入正数，整数最多 9 位，小数最多 2 位。"))
                            .font(.footnote).foregroundStyle(Palette.red)
                    }
                    Picker(tr("谁付的钱"), selection: $payer) {
                        ForEach(trip.people) { person in Text(person.name).tag(person.id) }
                    }
                }
                .listRowBackground(Palette.card)
                Section {
                    ForEach(trip.people) { person in
                        Toggle(person.name, isOn: included(person.id)).tint(Palette.ocean)
                    }
                } header: {
                    Text(tr("分给谁"))
                } footer: {
                    if chosen.isEmpty {
                        Text(tr("至少选择一位分摊人。"))
                    } else if cents > 0 {
                        Text(allocation)
                    }
                }
                .listRowBackground(Palette.card)
                if original != nil {
                    Button(tr("删除这笔开销"), role: .destructive) { deleting = true }
                        .listRowBackground(Palette.card)
                }
            }
            .scrollContentBackground(.hidden).background { KraftBackground() }
            .navigationTitle(original == nil ? tr("记一笔") : tr("编辑开销"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("保存"), action: save).disabled(!canSave).accessibilityIdentifier("saveBill")
                }
            }
            .confirmationDialog(tr("删除这笔开销？"), isPresented: $deleting, titleVisibility: .visible) {
                Button(tr("删除"), role: .destructive) {
                    if let original { trip.expenses.removeAll { $0.id == original.id } }
                    dismiss()
                }
                Button(tr("取消"), role: .cancel) {}
            }
        }
    }

    private var allocation: String {
        let split = Settlement.allocation(cents, currency: trip.currency, count: chosen.count)
        let share = money(split.share, trip.currency)
        let extra = participants.prefix(split.extra)
        let names = extra.compactMap { id in trip.people.first { $0.id == id }?.name }
        if names.isEmpty { return fmt("每人 %@", share) }
        return fmt("每人 %@，%@ 各多付 %@。", share, names.joined(separator: " / "), money(split.unit, trip.currency))
    }

    private func included(_ id: UUID) -> Binding<Bool> {
        Binding(get: { chosen.contains(id) }, set: { value in
            if value { chosen.insert(id) }
            else { chosen.remove(id) }
        })
    }

    private func save() {
        guard canSave else { return }
        let expense = Expense(id: original?.id ?? UUID(), title: clean, cents: cents,
                              payer: payer, participants: participants)
        if let i = trip.expenses.firstIndex(where: { $0.id == expense.id }) {
            trip.expenses[i] = expense
        } else {
            trip.expenses.append(expense)
        }
        dismiss()
    }
}
