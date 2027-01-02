import SwiftUI
import UIKit

struct BookPages: View {
    @Binding var trip: Trip
    @EnvironmentObject private var store: TripStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var forward = true
    @State private var selection: UUID?
    @State private var gallery = false
    @State private var pendingSticker: Decoration?
    @State private var stickerMotion: BookStickerMotion?
    @State private var wantsPro = false
    @State private var requestedStyle: LayoutStyle?
    @State private var paperPreview: BookPaperPreview?

    private var paper: Paper { store.settings.paper }

    var body: some View {
        let motion = reduceMotion ? nil : stickerMotion
        let preview = motion?.preview(of: trip) ?? trip
        let layout = BookLayout(trip: preview, paper: paper)
        let current = min(page, layout.pages.count - 1)
        let blendStart = paperPreview?.blendStart
        let request = blendStart == nil ? requestedStyle : nil
        ScrollView {
            VStack(spacing: 17) {
                heading
                press(layout, current, preview)
                if layout.sheetCount > 1 { volumes(layout, current) }
                styleChooser
                editor(layout, current, preview)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .environment(\.bookStickerMotion, motion)
        .task(id: request) {
            if let request { await changePaper(to: request) }
        }
        .task(id: blendStart) {
            guard let blendStart else { return }
            do { try await Task.sleep(for: .seconds(BookPaperPose.duration)) } catch { return }
            if !Task.isCancelled, paperPreview?.blendStart == blendStart { paperPreview?.previous = nil }
        }
        .task(id: motion) {
            guard let motion else { return }
            do { try await Task.sleep(for: .seconds(motion.duration)) } catch { return }
            if !Task.isCancelled, stickerMotion == motion { stickerMotion = nil }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced {
                stickerMotion = nil
                paperPreview?.previous = nil
            }
        }
        .onDisappear {
            stickerMotion = nil
            paperPreview?.previous = nil
        }
        .foregroundStyle(Palette.ink)
        .background { KraftBackground() }
        .navigationTitle(fmt("%@ 八页拼版", paper.rawValue))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ShareView(trip: self.trip, previewVolume: self.paper == .a4 && layout.sheetCount > 1 ? current / 8 : nil)
                } label: {
                    Label(tr("导出与分享"), systemImage: "square.and.arrow.up")
                }
                .disabled(requestedStyle != nil || motion != nil)
            }
        }
        .sheet(isPresented: $gallery, onDismiss: {
            if wantsPro {
                wantsPro = false
                store.showPaywall = true
            } else if let sticker = pendingSticker {
                pendingSticker = nil
                stickerMotion = reduceMotion ? nil : BookStickerMotion(item: sticker, at: Date())
                trip.stickers.append(sticker)
                selection = sticker.id
                haptic()
            }
        }) {
            BookStickerGallery(pro: store.hasPro) { kind in
                guard gallery else { return }
                if let kind {
                    pendingSticker = Decoration(kind: kind, page: current + 1, y: 0.44, angle: -6)
                } else { wantsPro = true }
                gallery = false
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 12) {
            Text(verbatim: tr("剪一刀，折三次"))
                .font(.system(.title2, weight: .heavy))
                .frame(maxWidth: .infinity, alignment: .leading)
            NavigationLink {
                BookFold()
            } label: {
                Label(tr("折法"), systemImage: "book.closed")
                    .font(.subheadline.bold()).foregroundStyle(Color.white)
                    .padding(.horizontal, 13).padding(.vertical, 10)
                    .background(Palette.ocean, in: Capsule())
            }
        }
    }

    private func press(_ layout: BookLayout, _ current: Int, _ preview: Trip) -> some View {
        let volume = current / 8
        return VStack(spacing: 10) {
            BookScale(size: paper.sheetSize) {
                BookPress(trip: preview, layout: layout, volume: volume)
                    .environment(\.bookPaperPreview, paperPreview)
            }
            .accessibilityHidden(true)
            .overlay {
                GeometryReader { proxy in
                    ForEach(Imposition.slots(in: proxy.size), id: \.page) { slot in
                        let index = volume * 8 + slot.page - 1
                        Button {
                            turn(to: index)
                        } label: {
                            ZStack(alignment: .topLeading) {
                                Rectangle().fill(Color.clear)
                                if index == current {
                                    Rectangle().strokeBorder(Palette.stamp, lineWidth: 2)
                                }
                                Text(verbatim: String(slot.page))
                                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 17, height: 17)
                                    .background(index == current ? Palette.stamp : Palette.midnight,
                                                in: Circle())
                                    .padding(3)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .frame(width: slot.frame.width, height: slot.frame.height)
                        .position(x: slot.frame.midX, y: slot.frame.midY)
                        .accessibilityLabel(Text(verbatim: fmt("第 %d 页", slot.page)))
                    }
                }
            }
            HStack(spacing: 8) {
                Perforation()
                    .stroke(Palette.ocean, style: StrokeStyle(lineWidth: 1.5, dash: [4, 2]))
                    .frame(width: 25, height: 1)
                Text(verbatim: tr("折线"))
                Spacer()
                Image(systemName: "scissors").foregroundStyle(Palette.stamp)
                Text(verbatim: tr("沿红线剪开"))
            }
            .padding(.horizontal, 5)
            .foregroundStyle(Palette.midnight)
            .font(.caption.weight(.semibold))
        }
        .padding(10)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.18), radius: 9, y: 5)
    }

    private func volumes(_ layout: BookLayout, _ current: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(fmt("已自动排成 %d 张纸，请逐张单面打印。", layout.sheetCount), systemImage: "doc.on.doc")
                .font(.subheadline.bold()).foregroundStyle(Palette.red)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(0..<layout.sheetCount, id: \.self) { index in
                        Button(fmt("第 %d 册", index + 1)) { turn(to: index * 8) }
                            .buttonStyle(.borderedProminent)
                            .tint(current / 8 == index ? Palette.stamp : Palette.ocean)
                            .foregroundStyle(Color.white)
                    }
                }
            }
        }
    }

    private var styleChooser: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(LayoutStyle.allCases, id: \.self) { style in
                    let ink = BookInk(style)
                    let locked = style.premium && !store.hasPro
                    Button {
                        if locked { store.showPaywall = true }
                        else { requestedStyle = style == trip.style ? nil : style }
                    } label: {
                        HStack(spacing: 6) {
                            StickerArt(kind: ink.mark).frame(width: 30, height: 30)
                            Text(style.label).font(.subheadline.bold())
                            if locked { Image(systemName: "lock.fill").font(.caption) }
                        }
                        .foregroundStyle(style == .festival ? Color.white : ink.ink)
                        .padding(.horizontal, 10).frame(minHeight: 44)
                        .background {
                            BookPaper(style: style, ink: ink)
                                .overlay(ink.stock.opacity(0.22))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(trip.style == style ? Palette.stamp : Color.clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("bookStyle-" + style.rawValue)
                    .accessibilityLabel(style.label + (locked ? " · " + tr("高级版") : ""))
                    .accessibilityAddTraits(trip.style == style ? .isSelected : [])
                }
            }
        }
    }

    @MainActor
    private func changePaper(to style: LayoutStyle) async {
        let book = trip.id
        let original = trip.style
        let next = await BookPaperTexture.load(style)
        guard !Task.isCancelled, requestedStyle == style else { return }
        var previous = paperPreview?.current
        if next != nil, !reduceMotion, previous?.style != original {
            previous = await BookPaperTexture.load(original)
        }
        guard !Task.isCancelled, requestedStyle == style else { return }
        requestedStyle = nil
        guard let next, trip.id == book, trip.style == original,
              !style.premium || store.hasPro else { return }
        paperPreview = BookPaperPreview(current: next, previous: reduceMotion ? nil : previous,
                                        started: Date())
        trip.style = style
        haptic()
    }

    private func editor(_ layout: BookLayout, _ current: Int, _ preview: Trip) -> some View {
        VStack(spacing: 11) {
            HStack {
                Text(verbatim: fmt("第 %d 页", current % 8 + 1))
                    .font(.system(.title3, weight: .bold))
                Spacer()
                Button {
                    gallery = true
                } label: {
                    Label(tr("贴纸和胶带"), systemImage: "plus.circle.fill")
                        .font(.subheadline.bold()).foregroundStyle(Color.white)
                        .padding(.horizontal, 13).padding(.vertical, 10)
                        .background(Palette.stamp, in: Capsule())
                }
                .accessibilityIdentifier("openStickerGallery")
            }
            HStack(spacing: 6) {
                turnButton(to: current - 1, previous: true, limit: layout.pages.count)
                canvas(layout, current, preview)
                    .frame(maxWidth: 330)
                    .id(current)
                    .transition(pageTransition)
                turnButton(to: current + 1, previous: false, limit: layout.pages.count)
            }
            if let id = selection, let item = trip.stickers.first(where: { $0.id == id }) {
                tools(item)
            } else if let motion = stickerMotion, motion.removing, !reduceMotion {
                tools(motion.item).disabled(true)
            }
            Text(verbatim: tr("轻点拼版选页。拖动贴纸，双指缩放或旋转。"))
                .font(.footnote).foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
        }
    }

    private func canvas(_ layout: BookLayout, _ current: Int, _ preview: Trip) -> some View {
        BookScale(size: layout.leafSize) {
            BookPage(trip: preview, layout: layout, index: current, includesStickers: false)
                .environment(\.bookPaperPreview, paperPreview)
        }
        .contentShape(Rectangle())
        .onTapGesture { selection = nil }
        .overlay {
            GeometryReader { proxy in
                ForEach(preview.stickers.filter { $0.page == current + 1 }) { item in
                    let peeling = stickerMotion?.removing == true && stickerMotion?.item.id == item.id
                    BookMovableSticker(item: item, size: proxy.size, selected: selection == item.id,
                                       select: { selection = item.id }, commit: update)
                        .allowsHitTesting(!peeling)
                        .accessibilityHidden(peeling)
                        .transition(.identity)
                }
            }
            .coordinateSpace(name: "leaf")
        }
        .clipped()
        .shadow(color: Color.black.opacity(0.18), radius: 6, y: 4)
    }

    private func tools(_ item: Decoration) -> some View {
        HStack(spacing: 3) {
            Button { update(item.transformed(scale: 0.85)) } label: {
                Label(tr("缩小"), systemImage: "minus.magnifyingglass")
            }
            Button { update(item.transformed(scale: 1.15)) } label: {
                Label(tr("放大"), systemImage: "plus.magnifyingglass")
            }
            Button { update(item.transformed(angle: -15)) } label: {
                Label(tr("向左转"), systemImage: "rotate.left")
            }
            Button { update(item.transformed(angle: 15)) } label: {
                Label(tr("向右转"), systemImage: "rotate.right")
            }
            Button(role: .destructive) {
                stickerMotion = reduceMotion ? nil : BookStickerMotion(
                    item: item, at: Date(), removing: true, previous: stickerMotion)
                selection = nil
                trip.stickers.removeAll { $0.id == item.id }
            } label: {
                Label(tr("移除贴纸"), systemImage: "trash")
            }
            .accessibilityIdentifier("removeSticker")
        }
        .labelStyle(.iconOnly).buttonStyle(.bordered)
    }

    private func turnButton(to index: Int, previous: Bool, limit: Int) -> some View {
        Button {
            turn(to: index)
        } label: {
            Image(systemName: previous ? "chevron.left" : "chevron.right")
                .font(.headline)
                .frame(width: 38, height: 46)
                .background(Palette.card, in: Capsule())
        }
        .disabled(!(0..<limit).contains(index))
        .opacity((0..<limit).contains(index) ? 1 : 0.3)
        .accessibilityLabel(Text(verbatim: previous ? tr("上一页") : tr("下一页")))
    }

    private var pageTransition: AnyTransition {
        if reduceMotion { return .identity }
        let closed = BookTurn(degrees: forward ? 88 : -88)
        let flat = BookTurn(degrees: 0)
        return .asymmetric(insertion: .modifier(active: closed, identity: flat),
                           removal: .modifier(active: BookTurn(degrees: -closed.degrees), identity: flat))
    }

    private func turn(to index: Int) {
        stickerMotion = nil
        selection = nil
        forward = index > page
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { page = index }
    }

    private func update(_ updated: Decoration) {
        guard let index = trip.stickers.firstIndex(where: { $0.id == updated.id }) else { return }
        selection = updated.id
        trip.stickers[index] = updated
        haptic()
    }

    private func haptic() {
        if store.settings.haptics && !store.isDemo {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

private struct BookTurn: ViewModifier {
    let degrees: Double
    func body(content: Content) -> some View {
        content.rotation3DEffect(.degrees(degrees), axis: (x: 0, y: 1, z: 0),
                                 anchor: .leading, perspective: 0.35)
            .opacity(degrees == 0 ? 1 : 0)
    }
}

private extension Decoration {
    func transformed(dx: Double = 0, dy: Double = 0, scale factor: Double = 1, angle turn: Double = 0) -> Decoration {
        var result = self
        result.x = min(0.96, max(0.04, x + dx))
        result.y = min(0.96, max(0.04, y + dy))
        result.scale = min(2.65, max(0.42, scale * factor))
        result.angle = (angle + turn).truncatingRemainder(dividingBy: 360)
        return result
    }
}

private struct BookMovableSticker: View {
    let item: Decoration
    let size: CGSize
    let selected: Bool
    let select: () -> Void
    let commit: (Decoration) -> Void
    @GestureState private var live: Decoration? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let current = live ?? item
        let bounds = current.size(on: size)
        BookStickerSurface(item: item, size: bounds, selected: selected || live != nil,
                           held: live != nil && !reduceMotion)
            .frame(minWidth: 42, minHeight: 42)
            .contentShape(Rectangle())
            .scaleEffect(live == nil || reduceMotion ? 1 : 1.11)
            .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.55), value: live != nil)
            .rotationEffect(.degrees(current.angle))
            .gesture(motion)
            .onTapGesture(perform: select)
            .position(current.center(on: size))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { select() }
            .accessibilityAction(named: Text(verbatim: tr("上移"))) { commit(item.transformed(dy: -0.05)) }
            .accessibilityAction(named: Text(verbatim: tr("下移"))) { commit(item.transformed(dy: 0.05)) }
            .accessibilityAction(named: Text(verbatim: tr("左移"))) { commit(item.transformed(dx: -0.05)) }
            .accessibilityAction(named: Text(verbatim: tr("右移"))) { commit(item.transformed(dx: 0.05)) }
    }

    private var motion: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("leaf"))
            .simultaneously(with: MagnificationGesture())
            .simultaneously(with: RotationGesture())
            .updating($live) { value, state, _ in
                state = transform(value.first?.first, value.first?.second, value.second)
            }
            .onEnded { value in
                commit(transform(value.first?.first, value.first?.second, value.second))
            }
    }

    private func transform(_ drag: DragGesture.Value?, _ magnification: CGFloat?, _ rotation: Angle?) -> Decoration {
        let offset = drag?.translation ?? .zero
        return item.transformed(dx: Double(offset.width / max(1, size.width)),
                                dy: Double(offset.height / max(1, size.height)),
                                scale: Double(magnification ?? 1), angle: rotation?.degrees ?? 0)
    }
}

private struct BookStickerGallery: View {
    let pro: Bool
    let choose: (StickerKind?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], spacing: 12) {
                    ForEach(StickerKind.allCases, id: \.self) { kind in
                        let locked = !pro && kind != .tape && !StickerKind.allCases.prefix(6).contains(kind)
                        Button {
                            choose(locked ? nil : kind)
                        } label: {
                            StickerArt(kind: kind)
                                .frame(width: 66, height: 66)
                                .padding(3)
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
                                .overlay(alignment: .bottomTrailing) {
                                    if locked {
                                        Image(systemName: "lock.fill")
                                            .font(.caption).foregroundStyle(Color.white)
                                            .padding(5).background(Palette.ocean, in: Circle())
                                    }
                                }
                        }
                        .accessibilityLabel(Text(verbatim: kind.label + (locked ? " · " + tr("高级版") : "")))
                        .accessibilityIdentifier("gallerySticker-" + kind.rawValue)
                    }
                }
                .padding()
            }
            .background { KraftBackground() }
            .navigationTitle(tr("贴纸和胶带"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("取消")) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
