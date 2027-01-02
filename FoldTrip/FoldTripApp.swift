import SwiftUI
import UIKit

@main
@MainActor
struct FoldTripApp: App {
    @StateObject private var store = TripStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TripRoot()
                .environmentObject(store)
                .tint(Palette.links[store.settings.theme])
                .task { await store.listenForPurchases() }
                .onChange(of: phase, initial: true) { _, next in
                    if next == .active {
                        store.activate()
                        Task { await store.refreshEntitlements() }
                    } else if next == .background && !store.isDemo {
                        store.flush()
                        store.snapshot()
                        Maintenance.schedule()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    store.activate()
                }
        }
        .backgroundTask(.appRefresh(Maintenance.identifier)) {
            guard !Launch.isUnitHost, Launch.demo == nil else { return }
            await Maintenance.run()
        }
    }
}

enum SectionPage: String { case edit, pages, paste, pack, split, today, memory, share, fold }
enum Route: Hashable {
    case book(UUID, SectionPage)
    case create, settings
}

private struct TripRoot: View {
    @EnvironmentObject private var store: TripStore
    @Environment(\.scenePhase) private var phase
    @State private var window = UUID()
    @State private var path: [Route] = []
    #if DEBUG
    @State private var previewed = false
    #endif

    var body: some View {
        let request = store.restoreRequest.flatMap { $0.window == window ? $0 : nil }
        let skipped = store.skippedWindows.contains(window)
        let generation = store.restoreGeneration
        Group {
            if Launch.demo == "paywall" {
                PaywallView().screenID("paywall")
            } else {
                NavigationStack(path: $path) {
                    Group {
                        if let state = Launch.demo, let page = SectionPage(rawValue: state),
                           let first = store.trips.first {
                            screen(first.id, page)
                        } else {
                            ShelfView(path: $path).screenID("shelf")
                        }
                    }
                    .accessibilityHidden(request != nil || skipped)
                    .navigationDestination(for: Route.self) { route in
                        Group {
                            switch route {
                            case .book(let id, let page): screen(id, page)
                            case .settings: SettingsView(window: window)
                            case .create:
                                TripForm { trip in
                                    guard store.restoreGeneration == generation else { return }
                                    if store.add(trip) { path = [.book(trip.id, .edit)] }
                                }
                            }
                        }
                        .accessibilityHidden(request != nil || skipped)
                    }
                }
                .id(generation)
            }
        }
        .allowsHitTesting(request == nil && !skipped)
        .accessibilityHidden(request != nil || skipped)
        .overlay {
            if let request, phase == .active {
                RestoreCard(request: request, currentCount: store.trips.count, expired: !store.canRestore(request),
                            cancel: { store.cancelRestore(request.id) },
                            confirm: { if phase == .active { store.confirmRestore(request.id) } })
                    .id(request.id)
            } else if skipped, phase == .active {
                SkippedFileCard { store.dismissSkippedFile(in: window) }
            }
        }
        .onDisappear { store.closeRestoreWindow(window) }
        .onChange(of: store.restoreGeneration) { _, _ in path = [] }
        #if DEBUG
        .onAppear {
            if !previewed, Launch.demo == "restore-preview" {
                previewed = true
                store.previewRestore(window: window)
            }
        }
        #endif
        .sheet(isPresented: $store.showPaywall) { PaywallView() }
        .alert(tr("提示"), isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button(tr("好")) { store.problem = nil }
        } message: { Text(store.problem ?? "") }
        .onOpenURL { url in
            guard !store.isDemo else { return }
            if url.isFileURL { store.receive(url, window: window); return }
            guard store.restoreRequest == nil, url.scheme == "foldtrip" else { return }
            if url.host == "unlock" { store.showPaywall = !store.hasPro }
            if url.host == "today", let id = UUID(uuidString: url.lastPathComponent),
               store.trip(id) != nil { path = [.book(id, .edit), .book(id, .today)] }
            if url.host == "shelf" { path = [] }
        }
    }

    @ViewBuilder
    private func screen(_ id: UUID, _ page: SectionPage) -> some View {
        if let trip = store.trip(id) {
            Group {
                switch page {
                case .edit: TripEditor(trip: trip, path: $path)
                case .pages: BookPages(trip: trip)
                case .paste: PasteView(trip: trip)
                case .pack: PackView(trip: trip)
                case .split: SplitView(trip: trip)
                case .today: TodayView(trip: trip)
                case .memory:
                    let target = store.target(for: id)
                    MemoryView(trip: trip, target: target).id(target)
                case .share: ShareView(trip: trip.wrappedValue)
                case .fold: BookFold()
                }
            }
            .screenID(page.rawValue)
        }
    }
}

private extension View {
    func screenID(_ state: String) -> some View {
        accessibilityElement(children: .contain).accessibilityIdentifier("screen-" + state)
    }
}
