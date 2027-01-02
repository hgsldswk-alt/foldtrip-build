import SwiftUI
import PhotosUI

struct MemoryView: View {
    @Binding var trip: Trip
    let target: TripStore.TripTarget
    @EnvironmentObject private var store: TripStore
    @State private var photos: [PhotosPickerItem] = []
    @State private var loading = false
    @State private var deleting: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text(tr("这次的回忆")).font(.system(.title, weight: .heavy))
                    Spacer()
                    StickerArt(kind: .instant).frame(width: 64, height: 64).rotationEffect(.degrees(10))
                }
                if trip.memories.isEmpty {
                    VStack(spacing: 16) {
                        StickerArt(kind: .camera).frame(width: 130, height: 130)
                        Text(tr("贴上照片，每一张都是一页回忆。")).multilineTextAlignment(.center)
                    }.frame(maxWidth: .infinity).paperCard()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 262), spacing: 24)], spacing: 30) {
                    ForEach($trip.memories) { $memory in
                        VStack(spacing: 10) {
                            TripPhoto(data: memory.photo, fill: false)
                                .frame(maxWidth: .infinity, maxHeight: 265)
                                .accessibilityElement(children: .ignore)
                                .accessibilityAddTraits(.isImage)
                                .accessibilityLabel(memory.caption.isEmpty ? tr("旅行照片") : memory.caption)
                            HStack {
                                TextField(tr("写下这一刻"), text: $memory.caption, axis: .vertical)
                                    .font(.system(.body, design: .serif))
                                Button(role: .destructive) { deleting = memory.id } label: {
                                    Image(systemName: "trash").frame(width: 40, height: 40)
                                }.accessibilityLabel(tr("删除照片"))
                            }
                        }
                        .padding(12).background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.16), radius: 7, y: 4)
                        .overlay(alignment: .top) {
                            StickerArt(kind: .flowerTape).frame(width: 92, height: 30).offset(y: -14)
                                .rotationEffect(.degrees(-6)).accessibilityHidden(true)
                        }
                        .rotationEffect(.degrees(memory.id == trip.memories.first?.id ? -1.7 : 1.5))
                    }
                }
            }.foregroundStyle(Palette.ink).padding(22).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
        .background { KraftBackground() }.navigationTitle(trip.title).navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            HStack {
                PhotosPicker(selection: $photos, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .images) {
                    if loading { ProgressView() } else { Label(tr("贴照片"), systemImage: "photo.badge.plus") }
                }.buttonStyle(TicketButton(fill: store.accent)).disabled(loading)
                NavigationLink(value: Route.book(trip.id, .pages)) {
                    Label(tr("折页预览"), systemImage: "book")
                }.buttonStyle(TicketButton(fill: Palette.ocean))
            }.frame(maxWidth: 650).padding().frame(maxWidth: .infinity).background(.regularMaterial)
        }
        .confirmationDialog(tr("删除照片？"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { id in
            Button(tr("删除照片"), role: .destructive) { trip.memories.removeAll { $0.id == id } }
        }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty, trip.id == target.id else { return }
            loading = true
            Task { [store, target] in
                await store.importMemories(items, to: target) { try await LocalPhoto.jpeg($0) }
                loading = false
                photos = []
            }
        }
    }
}
