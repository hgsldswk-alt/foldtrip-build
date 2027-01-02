import SwiftUI
import UIKit

struct PackView: View {
    @Binding var trip: Trip
    @EnvironmentObject private var store: TripStore
    @State private var name = ""
    @State private var editing: PackItem?
    @State private var replacement = ""
    @State private var onlyMissing = false
    @State private var reset = false
    @State private var saving = false
    @State private var templateName = ""
    @State private var removing: (id: UUID, generation: UUID)?
    @State private var templateGeneration: UUID?

    private var allTemplates: [PackTemplate] {
        store.library.packingLists.map { PackTemplate(title: $0.title, symbol: "bookmark.fill", items: $0.items) }
            + PackTemplates.all
    }

    private var cleanName: String { templateName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validTemplate: Bool {
        !cleanName.isEmpty && !allTemplates.contains { $0.title.lowercased() == cleanName.lowercased() }
    }

    private var packed: Int { trip.pack.filter(\.checked).count }
    private var visible: [PackItem] { trip.pack.filter { !onlyMissing || !$0.checked } }
    private var canAdd: Bool { isNew(name, excluding: nil) }

    var body: some View {
        let generation = store.restoreGeneration
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                progress
                templates
                checklist
            }
            .frame(maxWidth: 660).padding(16).frame(maxWidth: .infinity)
        }
        .background { KraftBackground() }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(tr("持物清单")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle(tr("只看未装好的"), isOn: $onlyMissing)
                    Button(tr("存为我的模板")) {
                        templateGeneration = generation
                        templateName = ""
                        saving = true
                    }.disabled(trip.pack.isEmpty)
                    if !store.library.packingLists.isEmpty {
                        Menu(tr("删除我的模板")) {
                            ForEach(store.library.packingLists) { list in
                                Button(list.title, role: .destructive) { removing = (list.id, generation) }
                            }
                        }
                    }
                    Button(tr("清除所有勾选"), role: .destructive) { reset = true }.disabled(packed == 0)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel(tr("清单选项"))
            }
        }
        .alert(tr("存为我的模板"), isPresented: $saving) {
            TextField(tr("模板名称"), text: $templateName)
            Button(tr("保存")) {
                guard let templateGeneration else { return }
                store.saveList(SavedPack(title: cleanName, items: trip.pack.map(\.title)), generation: templateGeneration)
            }.disabled(!validTemplate)
            Button(tr("取消"), role: .cancel) {}
        } message: { Text(tr("使用新名称保存所有物品，不保留勾选。")) }
        .confirmationDialog(tr("删除我的模板"), isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { list in
            Button(tr("删除"), role: .destructive) { store.removeList(list.id, generation: list.generation) }
            Button(tr("取消"), role: .cancel) {}
        }
        .confirmationDialog(tr("清除所有勾选？"), isPresented: $reset, titleVisibility: .visible) {
            Button(tr("清除勾选"), role: .destructive) {
                trip.pack = trip.pack.map { item in
                    var copy = item
                    copy.checked = false
                    return copy
                }
            }
            Button(tr("取消"), role: .cancel) {}
        }
        .alert(tr("修改物品名称"), isPresented: Binding(
            get: { editing != nil }, set: { if !$0 { editing = nil } }
        ), presenting: editing) { item in
            TextField(tr("物品名称"), text: $replacement)
            Button(tr("保存")) {
                guard let index = trip.pack.firstIndex(where: { $0.id == item.id }) else { return }
                trip.pack[index].title = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .disabled(!isNew(replacement, excluding: item.id))
            Button(tr("取消"), role: .cancel) {}
        }
    }

    private var progress: some View {
        HStack(spacing: 16) {
            StickerArt(kind: .suitcase)
                .frame(width: 84, height: 84).rotationEffect(.degrees(-8)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 9) {
                Text(trip.title).font(.subheadline).lineLimit(2).opacity(0.85)
                Text(fmt("装好 %d / %d 件", packed, trip.pack.count))
                    .font(.title2.bold().monospacedDigit()).contentTransition(.numericText())
                    .accessibilityIdentifier("packProgress")
                ProgressView(value: Double(packed), total: Double(max(trip.pack.count, 1)))
                    .tint(Palette.gold).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18).foregroundStyle(.white)
        .background {
            Palette.ocean.overlay {
                ArtImage("Cloth", fill: true).blendMode(.multiply).accessibilityHidden(true)
            }
            .compositingGroup()
            .clipShape(RoundedRectangle(cornerRadius: 17))
            .shadow(color: .black.opacity(0.15), radius: 7, y: 5)
        }
    }

    private var templates: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr("从模板添加")).font(.headline).foregroundStyle(Palette.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(allTemplates.enumerated()), id: \.offset) { _, template in
                        let merged = PackTemplates.adding(template.items, to: trip.pack)
                        let done = merged.count == trip.pack.count
                        Button {
                            trip.pack = merged
                            onlyMissing = false
                        } label: {
                            Label(template.title, systemImage: done ? "checkmark" : template.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(done ? Palette.muted : Palette.blue)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(Palette.card, in: Capsule())
                        }
                        .disabled(done)
                    }
                }
            }
        }
    }

    private var checklist: some View {
        LazyVStack(spacing: 4) {
            HStack {
                TextField(tr("自定义物品"), text: $name)
                    .onSubmit { addItem() }.submitLabel(.done)
                    .accessibilityIdentifier("packName")
                Button(action: addItem) {
                    Image(systemName: "plus.circle.fill").font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(!canAdd).accessibilityLabel(tr("添加物品")).accessibilityIdentifier("packAdd")
            }
            if visible.isEmpty {
                Stitch()
                Text(trip.pack.isEmpty ? tr("选个模板，或写下第一件行李。") : tr("都装好啦！"))
                    .foregroundStyle(Palette.muted).padding(.vertical)
            }
            ForEach(visible) { item in
                Stitch()
                HStack {
                    Button {
                        guard let index = trip.pack.firstIndex(where: { $0.id == item.id }) else { return }
                        withAnimation(.easeInOut(duration: 0.2)) { trip.pack[index].checked.toggle() }
                        if store.settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.checked ? "checkmark.square.fill" : "square")
                                .foregroundStyle(item.checked ? Palette.red : Palette.blue).font(.title3)
                            Text(item.title).strikethrough(item.checked)
                                .foregroundStyle(item.checked ? Palette.muted : Palette.ink)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(item.title)
                    .accessibilityValue(item.checked ? tr("已装好") : tr("还没装好"))
                    Menu {
                        Button(tr("改名")) { replacement = item.title; editing = item }
                        Button(tr("删除"), role: .destructive) { trip.pack.removeAll { $0.id == item.id } }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(Palette.muted)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(fmt("管理物品 %@", item.title))
                }
            }
        }
        .paperCard()
    }

    private func isNew(_ candidate: String, excluding id: UUID?) -> Bool {
        let value = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        return !value.isEmpty && !trip.pack.contains { $0.id != id && $0.title.lowercased() == value.lowercased() }
    }

    private func addItem() {
        guard canAdd else { return }
        trip.pack = PackTemplates.adding([name], to: trip.pack)
        name = ""
        onlyMissing = false
    }
}
