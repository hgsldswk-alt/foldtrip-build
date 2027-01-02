import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let window: UUID
    @EnvironmentObject private var store: TripStore
    @State private var importing = false
    @State private var importGeneration: UUID?
    @State private var package: SharePackage?

    var body: some View {
        let generation = store.restoreGeneration
        Form {
            Section(tr("装帧")) {
                Picker(tr("纸张"), selection: option(\.paper)) {
                    ForEach(Paper.allCases, id: \.self) { paper in Text(verbatim: paper.rawValue).tag(paper) }
                }
                Picker(tr("默认版式"), selection: Binding(get: { store.settings.style }, set: { value in
                    guard generation == store.restoreGeneration else { return }
                    if value.premium && !store.hasPro { store.showPaywall = true }
                    else { store.configure(generation: generation) { $0.style = value } }
                })) {
                    ForEach(LayoutStyle.allCases, id: \.self) { style in
                        Text(style.label + (style.premium && !store.hasPro ? " +" : "")).tag(style)
                    }
                }
                Picker(tr("主题色"), selection: option(\.theme)) {
                    ForEach(Palette.fills.indices, id: \.self) { i in
                        HStack {
                            Circle().fill(Palette.fills[i]).frame(width: 15, height: 15)
                            Text(Palette.names[i])
                        }.tag(i)
                    }
                }
                Toggle(tr("触感反馈"), isOn: option(\.haptics))
            }.listRowBackground(Palette.card)
            Section(tr("小组件")) {
                if store.hasPro {
                    Picker(tr("显示旅册"), selection: Binding(get: { store.library.pinnedID }, set: { store.pin($0, generation: generation) })) {
                        Text(tr("自动选择最近行程")).tag(nil as UUID?)
                        ForEach(store.trips) { trip in Text(trip.title).tag(Optional(trip.id)) }
                    }
                } else {
                    Button { store.showPaywall = true } label: {
                        Label(tr("解锁桌面和锁屏小组件"), systemImage: "lock")
                    }
                }
            }.listRowBackground(Palette.card)
            Section {
                Button {
                    guard generation == store.restoreGeneration else { return }
                    importGeneration = generation
                    importing = true
                } label: {
                    Label(tr("导入旅册或备份"), systemImage: "square.and.arrow.down")
                }.accessibilityIdentifier("importFile")
                Button(action: exportBackup) {
                    Label(tr("导出完整备份"), systemImage: "square.and.arrow.up")
                }.disabled(store.unreadable)
                ForEach(store.backups, id: \.self) { file in
                    Button {
                        guard generation == store.restoreGeneration else { return }
                        store.receive(file, window: window)
                    } label: {
                        Label(file.deletingPathExtension().lastPathComponent, systemImage: "clock.arrow.circlepath")
                    }
                }
            } header: { Text(tr("备份与恢复")) } footer: {
                Text(tr("资料仅存本机。每天首次运行或后台刷新时备份，保留最近七份。点日期可恢复。"))
            }.listRowBackground(Palette.card)
            Section {
                if store.hasPro { Label(tr("高级版已解锁"), systemImage: "checkmark.seal.fill") }
                else {
                    Button(tr("查看高级版")) { store.showPaywall = true }
                }
                Button(tr("恢复购买")) { Task { await store.purchase(restore: true) } }
                    .disabled(store.purchasing)
                if let message = store.purchaseMessage { Text(message).font(.footnote) }
            }.listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden).background { KraftBackground() }
        .navigationTitle(tr("设置")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $package) { SystemShare(package: $0) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [
            UTType(exportedAs: "com.hgsldswk.foldtrip.book", conformingTo: .json),
            UTType(exportedAs: "com.hgsldswk.foldtrip.backup", conformingTo: .json), .json
        ]) { result in
            defer { importGeneration = nil }
            guard importGeneration == store.restoreGeneration else { return }
            switch result {
            case .success(let file): store.receive(file, window: window)
            case .failure(let failure): store.problem = failure.localizedDescription
            }
        }
    }

    private func option<T>(_ key: WritableKeyPath<Preferences, T>) -> Binding<T> {
        let generation = store.restoreGeneration
        return Binding(get: { store.settings[keyPath: key] }, set: { newValue in
            store.configure(generation: generation) { $0[keyPath: key] = newValue }
        })
    }

    private func exportBackup() {
        do {
            package = try SharePackage(data: Archive(library: store.library).encoded(), filename: "FoldTrip.foldbackup")
        } catch { store.problem = tr("导出失败，请检查储存空间。") }
    }
}
