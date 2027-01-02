import SwiftUI
import WidgetKit
import StoreKit
import UserNotifications

@MainActor
final class TripStore: ObservableObject {
    @Published private(set) var library = Library() {
        didSet {
            if let request = restoreRequest, expiredRequestID != request.id, library != request.baseline {
                expiredRequestID = request.id
            }
        }
    }
    private var expiredRequestID: UUID?
    @Published private(set) var hasPro = false
    @Published var showPaywall = false
    @Published var problem: String?
    @Published var product: Product?
    @Published var purchasing = false
    @Published var purchaseMessage: String?
    @Published private(set) var restoreRequest: RestoreRequest?
    @Published private(set) var skippedWindows: Set<UUID> = []
    @Published var backups: [URL] = []
    @Published private(set) var unreadable = false
    private let repo: Repository
    private let isolated: Bool
    private var reminders: Task<Void, Never>?
    private var pendingSave: Task<Void, Never>?
    @Published private(set) var restoreGeneration = UUID()
    let isDemo: Bool

    var settings: Preferences { library.settings }
    var accent: Color { Palette.fills[settings.theme] }
    var trips: [Trip] { library.trips }
    var canAdd: Bool { hasPro || trips.count < 2 }

    init(isolatedRepository: Repository? = nil) {
        repo = isolatedRepository ?? .local
        isolated = isolatedRepository != nil
        isDemo = isolatedRepository == nil && (Launch.demo != nil || Launch.isUnitHost)
        if isDemo {
            guard !Launch.isUnitHost else { return }
            library = Demo.library()
            hasPro = Launch.demo != "paywall"
            return
        }
        if !isolated { hasPro = WidgetCache.unlocked }
        do { library = try repo.read() }
        catch { unreadable = true; problem = TravelIssue.missing.localizedDescription }
        backups = (try? repo.backups()) ?? []
    }

    func setPro(_ value: Bool) {
        guard !isDemo else { return }
        hasPro = value
        guard !isolated else { return }
        WidgetCache.unlocked = value
        WidgetCenter.shared.reloadAllTimelines()
    }

    func trip(_ id: UUID) -> Binding<Trip>? {
        guard let fallback = trips.first(where: { $0.id == id }) else { return nil }
        let origin = target(for: id)
        return Binding(get: {
            guard let i = self.index(for: origin) else { return fallback }
            return self.trips[i]
        }, set: { updated in
            guard updated.id == id, let i = self.index(for: origin) else { return }
            self.library.trips[i] = updated
            self.queueSave()
        })
    }

    struct TripTarget: Hashable {
        let id: UUID
        fileprivate let generation: UUID
    }

    func target(for id: UUID) -> TripTarget {
        TripTarget(id: id, generation: restoreGeneration)
    }

    private func index(for target: TripTarget) -> Int? {
        guard target.generation == restoreGeneration else { return nil }
        return trips.firstIndex { $0.id == target.id }
    }

    func importMemories<Item>(_ items: [Item], to target: TripTarget,
                              load: @MainActor (Item) async throws -> Data) async {
        var photos: [MemoryPhoto] = []
        var failed = false
        for item in items {
            guard !Task.isCancelled, index(for: target) != nil else { return }
            do { photos.append(MemoryPhoto(photo: try await load(item))) }
            catch { failed = true }
        }
        guard !Task.isCancelled, let i = index(for: target) else { return }
        if !photos.isEmpty {
            library.trips[i].memories.append(contentsOf: photos)
            queueSave()
        }
        if failed { problem = TravelIssue.photo.localizedDescription }
    }

    func saveForm(_ draft: Trip, original: Trip, to target: TripTarget) -> Bool {
        guard draft.id == target.id, original.id == target.id, let i = index(for: target) else { return false }
        var live = trips[i]
        let originalCover = (original.scene, original.cover)
        let draftCover = (draft.scene, draft.cover)
        if draftCover != originalCover {
            let liveCover = (live.scene, live.cover)
            guard liveCover == originalCover || liveCover == draftCover else { return false }
            live.scene = draft.scene
            live.cover = draft.cover
        }
        if draft.title != original.title { live.title = draft.title }
        if draft.style != original.style { live.style = draft.style }
        if draft.currency != original.currency, live.expenses.isEmpty,
           !live.days.contains(where: { $0.stops.contains { $0.cents != 0 } }) {
            live.currency = draft.currency
        }
        if draft.start != original.start || draft.zoneID != original.zoneID {
            live.days = Journey.rebased(live.days, from: live.calendar, start: draft.start, to: draft.calendar)
            live.zoneID = draft.zoneID
        }
        library.trips[i] = live
        queueSave()
        return true
    }

    struct StopEdit: Identifiable {
        let target: TripTarget
        let dayID: UUID
        let date: Date
        let currency: String
        let stop: Stop
        let isNew: Bool
        var id: UUID { stop.id }

        init(target: TripTarget, day: TripDay, currency: String, existing: Stop? = nil) {
            self.target = target
            dayID = day.id
            date = day.date
            self.currency = currency
            stop = existing ?? Stop(minute: 540, title: "")
            isNew = existing == nil
        }
    }

    func saveStop(_ updated: Stop, edit: StopEdit) -> Bool {
        guard updated.id == edit.id, let i = index(for: edit.target), trips[i].currency == edit.currency,
              let d = trips[i].days.firstIndex(where: { $0.id == edit.dayID && $0.date == edit.date }) else { return false }
        if edit.isNew {
            guard !trips[i].days.contains(where: { $0.stops.contains { $0.id == edit.id } }) else { return false }
            library.trips[i].days[d].stops.append(updated)
        } else {
            guard let j = trips[i].days[d].stops.firstIndex(of: edit.stop) else { return false }
            library.trips[i].days[d].stops[j] = updated
        }
        queueSave()
        return true
    }

    func removeDay(_ day: TripDay, from target: TripTarget) -> UUID? {
        guard let i = index(for: target), trips[i].days.count > 1,
              let d = trips[i].days.firstIndex(of: day) else { return nil }
        library.trips[i].days.remove(at: d)
        queueSave()
        return trips[i].days[min(d, trips[i].days.count - 1)].id
    }

    func configure(generation: UUID? = nil, _ action: (inout Preferences) -> Void) {
        guard generation == restoreGeneration || (isolated && generation == nil) else { return }
        action(&library.settings)
        flush()
    }

    func saveList(_ list: SavedPack, generation: UUID? = nil) {
        guard generation == nil || generation == restoreGeneration else { return }
        var proposed = library
        proposed.packingLists.insert(list, at: 0)
        _ = commit(proposed)
    }

    func removeList(_ id: UUID, generation: UUID) {
        guard generation == restoreGeneration else { return }
        var proposed = library
        proposed.packingLists.removeAll { $0.id == id }
        _ = commit(proposed)
    }

    func pin(_ id: UUID?, generation: UUID? = nil) {
        guard generation == restoreGeneration || (isolated && generation == nil) else { return }
        if let id, !trips.contains(where: { $0.id == id }) { return }
        library.pinnedID = id
        flush()
    }

    @discardableResult
    func add(_ trip: Trip) -> Bool {
        guard !unreadable else { problem = TravelIssue.missing.localizedDescription; return false }
        guard canAdd else { showPaywall = true; return false }
        var item = trip
        if trips.contains(where: { $0.id == item.id }) { item.id = UUID() }
        var proposed = library
        proposed.trips.insert(item, at: 0)
        return commit(proposed)
    }

    func promote(_ id: UUID) {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return }
        var proposed = library
        let item = proposed.trips.remove(at: i)
        proposed.trips.insert(item, at: 0)
        _ = commit(proposed)
    }

    func delete(_ id: UUID) {
        var proposed = library
        proposed.trips.removeAll { $0.id == id }
        if proposed.pinnedID == id { proposed.pinnedID = nil }
        _ = commit(proposed)
    }

    func delete(_ target: TripTarget) {
        guard index(for: target) != nil else { return }
        delete(target.id)
    }

    struct RestoreRequest: Identifiable {
        let id = UUID()
        let window: UUID?
        let filename: String
        let backup: Library
        let baseline: Library
        fileprivate let generation: UUID
        var skippedFile = false
    }

    var pendingRestore: Library? {
        get { restoreRequest?.backup }
        set {
            guard isolated, restoreRequest?.window == nil else { return }
            if let newValue {
                stageRestore(newValue, filename: "", window: nil)
            } else if let id = restoreRequest?.id {
                cancelRestore(id)
            }
        }
    }

    private func stageRestore(_ backup: Library, filename: String, window: UUID?) {
        guard restoreRequest == nil else { return }
        restoreRequest = RestoreRequest(window: window, filename: filename, backup: backup,
                                        baseline: library, generation: restoreGeneration)
    }

    func receive(_ url: URL, window: UUID? = nil) {
        if let owner = restoreRequest {
            restoreRequest?.skippedFile = true
            if let window, owner.window != window { skippedWindows.insert(window) }
            return
        }
        guard !isDemo, window != nil || isolated else { return }
        if let window { skippedWindows.remove(window) }
        guard url.isFileURL else { problem = TravelIssue.invalid.localizedDescription; return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let file = try Archive.decode(Data(contentsOf: url, options: .mappedIfSafe))
            if var book = file.trip {
                book.id = UUID()
                book.stopReminder = false
                book.departureReminder = false
                if add(book) { problem = fmt("已导入《%@》", book.title) }
            } else if let backup = file.library {
                stageRestore(backup, filename: url.lastPathComponent, window: window)
            }
        } catch { problem = TravelIssue.invalid.localizedDescription }
    }

    func canRestore(_ request: RestoreRequest) -> Bool {
        restoreRequest?.id == request.id && expiredRequestID != request.id &&
            restoreGeneration == request.generation && library == request.baseline
    }

    func cancelRestore(_ id: UUID) {
        guard restoreRequest?.id == id else { return }
        restoreRequest = nil
    }

    func dismissSkippedFile(in window: UUID) { skippedWindows.remove(window) }

    func closeRestoreWindow(_ window: UUID) {
        dismissSkippedFile(in: window)
        if let request = restoreRequest, request.window == window { cancelRestore(request.id) }
    }

    @discardableResult
    func confirmRestore(_ id: UUID) -> Bool {
        guard let request = restoreRequest, request.id == id else { return false }
        guard canRestore(request) else {
            cancelRestore(id)
            problem = tr("旅册或设置已更改。请重新选择备份。")
            return false
        }
        defer { cancelRestore(id) }
        guard commit(request.backup) else { return false }
        unreadable = false
        restoreGeneration = UUID()
        return true
    }

    func restore(_ backup: Library) {
        guard isolated else { return }
        if restoreRequest == nil { stageRestore(backup, filename: "", window: nil) }
        guard let request = restoreRequest, request.window == nil, request.backup == backup else { return }
        confirmRestore(request.id)
    }

    #if DEBUG
    func previewRestore(window: UUID) {
        guard isDemo, Launch.demo == "restore-preview", restoreRequest == nil else { return }
        stageRestore(Library(trips: Array(trips.dropFirst().prefix(1))), filename: "Tokyo.foldbackup", window: window)
        receive(URL(fileURLWithPath: "/skipped.foldtrip"), window: window)
        if CommandLine.arguments.contains("-restore-expired"), !trips.isEmpty { library.trips.removeLast() }
    }
    #endif

    private func queueSave() {
        guard !isDemo else { return }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            self?.flush()
        }
    }

    func flush() {
        guard !unreadable, !isDemo else { return }
        _ = commit(library)
    }

    private func commit(_ new: Library) -> Bool {
        if isDemo { library = new; return true }
        do {
            try repo.write(new)
            pendingSave?.cancel()
            pendingSave = nil
            library = new
        } catch {
            problem = (error as? TravelIssue ?? .save).localizedDescription
            return false
        }
        syncServices()
        return true
    }

    func activate() {
        guard !isDemo, !unreadable else { return }
        snapshot()
        syncServices()
    }

    func snapshot() {
        guard !isDemo, !unreadable else { return }
        do {
            try repo.snapshot()
            backups = try repo.backups()
        } catch { problem = tr("自动备份未完成，请检查可用空间。") }
    }

    private func syncServices() {
        guard !isolated else { return }
        TripActivityController.reconcile(trips)
        do {
            try WidgetCache.publish(library)
            WidgetCenter.shared.reloadAllTimelines()
        } catch { problem = tr("无法更新小组件，请检查应用组。") }
        reminders?.cancel()
        reminders = Task {
            do { try await Reminders.refresh(library) }
            catch is CancellationError { return }
            catch { problem = tr("提醒更新失败，请检查通知设置。") }
        }
    }

    func allowNotifications() async -> Bool {
        guard !isolated else { return false }
        if isDemo { return true }
        do {
            if try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) {
                return true
            }
        } catch { }
        problem = tr("请在系统设置里允许手作旅册发送通知。")
        return false
    }
}
