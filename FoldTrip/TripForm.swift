import SwiftUI
import PhotosUI
import ImageIO

enum LocalPhoto {
    static func jpeg(_ input: PhotosPickerItem) async throws -> Data {
        guard let bytes = try await input.loadTransferable(type: Data.self),
              let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { throw TravelIssue.photo }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 1800,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let result = UIImage(cgImage: image).jpegData(compressionQuality: 0.84) else { throw TravelIssue.photo }
        return result
    }
}

struct TripForm: View {
    @EnvironmentObject private var store: TripStore
    @Environment(\.dismiss) private var dismiss
    @State private var existing: (trip: Trip, target: TripStore.TripTarget)?
    private let create: ((Trip) -> Void)?
    @State private var draft: Trip
    @State private var dayCount = 3
    @State private var photo: PhotosPickerItem?
    @State private var loading = false
    @State private var initialized = false
    @State private var saveFailed = false

    init(editing trip: Trip, target: TripStore.TripTarget) {
        _existing = State(initialValue: (trip, target))
        _draft = State(initialValue: trip)
        create = nil
    }

    init(create: @escaping (Trip) -> Void) {
        self.create = create
        let date = Journey.calendar(TimeZone.current.identifier).startOfDay(for: Date())
        _draft = State(initialValue: Trip(title: "", days: [TripDay(date: date)]))
    }

    private var start: Binding<Date> {
        Binding(get: { draft.start }, set: { value in
            draft.days = Journey.rebased(draft.days, from: draft.calendar, start: value, to: draft.calendar)
        })
    }

    private var zone: Binding<String> {
        Binding(get: { draft.zoneID }, set: { value in
            let cal = Journey.calendar(value)
            let local = draft.calendar.dateComponents([.year, .month, .day], from: draft.start)
            guard let first = cal.date(from: local) else { return }
            draft.days = Journey.rebased(draft.days, from: draft.calendar, start: first, to: cal)
            draft.zoneID = value
        })
    }

    var body: some View {
        Form {
            Section {
                CoverImage(trip: draft).aspectRatio(10.0 / 7, contentMode: .fit)
                    .frame(maxWidth: 460).clipShape(RoundedRectangle(cornerRadius: 12))
                    .frame(maxWidth: .infinity)
                    .overlay { if loading { ProgressView().padding().background(.thinMaterial, in: Circle()) } }
                HStack(spacing: 10) {
                    ForEach(SceneArt.allCases, id: \.self) { scene in
                        Button {
                            photo = nil
                            draft.scene = scene
                            draft.cover = nil
                        } label: {
                            CoverArt(scene: scene).aspectRatio(1.35, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay {
                                    if draft.scene == scene && draft.cover == nil {
                                        RoundedRectangle(cornerRadius: 7).stroke(Palette.red, lineWidth: 3)
                                    }
                                }
                        }.buttonStyle(.plain).accessibilityLabel(scene.label).disabled(loading)
                    }
                }
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(tr("用我的照片做封面"), systemImage: "photo.on.rectangle.angled")
                }.disabled(loading)
            }.listRowBackground(Palette.card)
            Section {
                TextField(tr("旅册名称"), text: $draft.title).accessibilityIdentifier("tripTitle")
                DatePicker(tr("出发日期"), selection: start, displayedComponents: .date)
                    .environment(\.calendar, draft.calendar).environment(\.timeZone, draft.calendar.timeZone)
                if existing == nil {
                    Stepper(durationText(dayCount), value: $dayCount, in: 1...365)
                }
                NavigationLink {
                    ZonePicker(zone: zone)
                } label: {
                    LabeledContent(tr("目的地时区"), value: draft.zoneID)
                }
                Picker(tr("货币"), selection: $draft.currency) {
                    ForEach(codes, id: \.self) { code in Text(verbatim: code).tag(code) }
                }.disabled(!draft.expenses.isEmpty || draft.days.contains { $0.stops.contains { $0.cents != 0 } })
                Picker(tr("版式"), selection: Binding(get: { draft.style }, set: { next in
                    if next.premium && !store.hasPro { store.showPaywall = true } else { draft.style = next }
                })) {
                    ForEach(LayoutStyle.allCases, id: \.self) { style in
                        Text(style.label + (style.premium && !store.hasPro ? " +" : "")).tag(style)
                    }
                }
            }.listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden).background { KraftBackground() }
        .navigationTitle(existing == nil ? tr("新建旅册") : tr("封面与日期"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("保存"), action: finish).bold().accessibilityIdentifier("saveTrip")
                    .disabled(loading || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .alert(tr("提示"), isPresented: $saveFailed) {
            Button(tr("好"), role: .cancel) {}
        } message: {
            Text(tr("未能保存。封面已更改或旅册已失效，草稿仍在本页。"))
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if existing == nil {
                draft.style = store.settings.style.premium && !store.hasPro ? .ticket : store.settings.style
            }
        }
        .task(id: photo) {
            guard let photo else { return }
            loading = true
            defer { loading = false }
            do {
                let data = try await LocalPhoto.jpeg(photo)
                if !Task.isCancelled { draft.cover = data }
            } catch {
                if !Task.isCancelled { store.problem = TravelIssue.photo.localizedDescription }
            }
        }
    }

    private var codes: [String] {
        let popular = ["CNY", "JPY", "USD", "EUR", "GBP", "HKD", "TWD", "KRW", "THB", "CAD", "AUD", "SGD"]
        let all = Locale.Currency.isoCurrencies.map(\.identifier) + [draft.currency]
        return popular + Set(all).subtracting(popular).sorted()
    }

    private func finish() {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing {
            var edited = draft
            edited.title = title
            guard store.saveForm(edited, original: existing.trip, to: existing.target) else {
                saveFailed = true
                return
            }
            dismiss()
            return
        }
        draft.title = title
        let first = draft.start
        let cal = draft.calendar
        draft.days = (0..<dayCount).compactMap { index in
            cal.date(byAdding: .day, value: index, to: first).map { TripDay(date: $0) }
        }
        create?(draft)
    }
}

private struct ZonePicker: View {
    @Binding var zone: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var zones: [String] {
        TimeZone.knownTimeZoneIdentifiers.filter { id in
            query.isEmpty || id.localizedCaseInsensitiveContains(query) || name(id).localizedCaseInsensitiveContains(query)
        }
    }
    private func name(_ id: String) -> String {
        TimeZone(identifier: id)?.localizedName(for: .generic, locale: .current) ?? id
    }
    var body: some View {
        List(zones, id: \.self) { id in
            Button {
                zone = id
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(name(id)).foregroundStyle(Palette.ink)
                        Text(id).font(.caption).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    if zone == id { Image(systemName: "checkmark") }
                }
            }.listRowBackground(Palette.card)
        }
        .scrollContentBackground(.hidden).background { KraftBackground() }
        .searchable(text: $query).navigationTitle(tr("目的地时区"))
    }
}
