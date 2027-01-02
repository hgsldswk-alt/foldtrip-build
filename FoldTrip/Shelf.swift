import SwiftUI

struct ShelfView: View {
    @EnvironmentObject private var store: TripStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var headlineSize: CGFloat = 22
    @Binding var path: [Route]
    @State private var deletion: TripStore.TripTarget?

    private var previews: [String] {
        var names = ["Kraft", "Cloth"]
        if let trip = store.trips.first {
            if trip.cover == nil { names.append(ArtCatalog.desk(trip.scene, thumbnail: false)) }
            names.append("Seal")
            for item in store.trips.dropFirst().prefix(2) where item.cover == nil {
                names.append(ArtCatalog.desk(item.scene, thumbnail: true))
            }
        } else {
            names.append("OpenBook")
        }
        return names
    }

    var body: some View {
        GeometryReader { proxy in
            let width = min(560, max(proxy.size.width * 0.81, min(304, proxy.size.width - 36)))
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let now = store.isDemo ? Demo.now : context.date
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        masthead(width: width)
                        if let trip = store.trips.first {
                            feature(trip, now: now, width: width)
                            library(now: now, width: width)
                            footer(trip)
                        } else {
                            empty
                        }
                    }
                    .frame(width: width)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background { KraftBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: previews) { await ArtPreviews.shared.preload(previews) }
        .confirmationDialog(tr("删除这本旅册及其中的照片？"), isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), titleVisibility: .visible, presenting: deletion) { item in
            Button(tr("删除旅册"), role: .destructive) { store.delete(item) }
            Button(tr("取消"), role: .cancel) {}
        }
    }

    private func masthead(width: CGFloat) -> some View {
        Text(verbatim: tr("手作旅册"))
            .font(.system(size: min(90, width * 0.202), weight: .heavy))
            .lineLimit(1).minimumScaleFactor(0.42)
            .foregroundStyle(Palette.ink)
            .frame(width: width * 0.85)
            .frame(width: width, height: min(156, width * 0.39))
            .accessibilityAddTraits(.isHeader)
    }

    private func feature(_ trip: Trip, now: Date, width: CGFloat) -> some View {
        let inset = width * 0.052
        let stampSize = min(104, width * 0.222)
        let heading = headlineSize * min(1.3, width / 316)
        return VStack(spacing: 0) {
            Button { path.append(.book(trip.id, .pages)) } label: {
                DeskBook(trip: trip, thumbnail: false)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("折页预览"))
            .accessibilityHint(fmt("一张 %@ · 剪一刀 · 折成八页", store.settings.paper.rawValue))
            .accessibilityIdentifier("openPages")

            VStack(spacing: min(16, width * 0.036)) {
                Button { path.append(.book(trip.id, .edit)) } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: trip.title + " ·")
                                .font(.system(size: heading, weight: .bold))
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            Text(verbatim: shortDate(trip.start, trip.zoneID, weekday: false)
                                 + " · " + durationText(trip.days.count))
                                .font(.system(size: heading * 0.9, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        }
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        CountdownSeal(trip: trip, now: now, size: stampSize)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: trip.title))
                .accessibilityValue(Text(verbatim: shortDate(trip.start, trip.zoneID) + " · "
                    + durationText(trip.days.count) + " · " + Journey.countdown(trip, now: now)))
                .accessibilityHint(tr("编辑行程"))
                .accessibilityIdentifier("openEditor")
                actions(trip)
            }
            .padding(.horizontal, inset)
            .padding(.top, max(8, width * 0.023))
            .padding(.bottom, inset)
        }
        .background(Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: min(22, width * 0.05), style: .continuous))
        .shadow(color: Color.black.opacity(0.25), radius: 8, y: 7)
    }

    private func actions(_ trip: Trip) -> some View {
        let stack = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12))
                                        : AnyLayout(HStackLayout(spacing: 11))
        return stack {
            Button(tr("粘贴成行程")) { path.append(.book(trip.id, .paste)) }
                .buttonStyle(TicketButton(fill: Palette.stamp, compact: true))
            Button(tr("当天模式")) { path.append(.book(trip.id, .today)) }
                .buttonStyle(TicketButton(fill: Palette.ocean, compact: true))
        }
        .lineLimit(typeSize >= .xxLarge ? nil : 1)
        .minimumScaleFactor(0.72)
    }

    private func library(now: Date, width: CGFloat) -> some View {
        let books = Array(store.trips.dropFirst()) + Array(store.trips.prefix(1))
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 14),
                            count: typeSize.isAccessibilitySize ? 1 : 2)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                Text(tr("我的旅册")).font(.title3.bold())
                    .foregroundStyle(Palette.ink)
                    .accessibilityValue(Text(verbatim: String(books.count)))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                tools
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 15) {
                ForEach(books) { trip in
                    thumbnail(trip, now: now)
                }
            }
        }
        .padding(.top, min(32, width * 0.056))
    }

    private func thumbnail(_ trip: Trip, now: Date) -> some View {
        let target = store.target(for: trip.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button { path.append(.book(trip.id, .edit)) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    DeskBook(trip: trip, thumbnail: true)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    Text(verbatim: trip.title)
                        .font(.headline).foregroundStyle(Palette.ink)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 0) {
                Text(verbatim: Journey.countdown(trip, now: now))
                    .font(.footnote.weight(.medium)).foregroundStyle(Palette.muted)
                    .padding(.leading, 3)
                Spacer(minLength: 0)
                Menu {
                    Button(tr("放到书架首位")) {
                        guard target == store.target(for: trip.id) else { return }
                        withAnimation { store.promote(trip.id) }
                    }
                    Button(tr("分享")) { path.append(.book(trip.id, .share)) }
                    Button(tr("删除旅册"), role: .destructive) { deletion = target }
                } label: {
                    Image(systemName: "ellipsis").font(.headline)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(tr("更多操作"))
                .accessibilityValue(Text(verbatim: trip.title))
            }
        }
        .padding([.top, .horizontal], 8)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: Color.black.opacity(0.16), radius: 5, y: 4)
    }

    private var tools: some View {
        Group {
            Button { path.append(.settings) } label: {
                Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("设置"))
            Button(action: create) {
                Image(systemName: "plus").font(.title3.bold()).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(tr("新建旅册")).accessibilityIdentifier("newBook")
        }
        .foregroundStyle(Palette.ink)
    }

    private func footer(_ trip: Trip) -> some View {
        VStack(spacing: 4) {
            Button { path.append(.book(trip.id, .pages)) } label: {
                Label(fmt("一张 %@ · 剪一刀 · 折成八页", store.settings.paper.rawValue),
                      systemImage: "scissors")
                    .font(.subheadline.bold()).frame(minHeight: 44)
            }
            sampleButton
            privacy
        }
        .foregroundStyle(Palette.ink)
        .padding(.top, 20)
    }

    private var empty: some View {
        VStack(spacing: 16) {
            HStack(spacing: 0) {
                Spacer()
                tools
            }
            VStack(spacing: 16) {
                EmptyArt().aspectRatio(10.0 / 7, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                Text(tr("一张纸，一本小旅行")).font(.title2.bold())
                Text(fmt("一张 %@ · 剪一刀 · 折成八页", store.settings.paper.rawValue))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.blue)
                Button(tr("先做第一本"), action: create).buttonStyle(TicketButton(fill: store.accent))
                sampleButton
                Button { path.append(.settings) } label: {
                    Text(tr("导入旅册或备份"))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .paperCard()
            privacy
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Palette.ink)
    }

    private var privacy: some View {
        Label(tr("离线可用 · 无广告 · 免登录"), systemImage: "checkmark.seal.fill")
            .font(.caption.weight(.medium)).foregroundStyle(Palette.ink)
    }

    private var sampleButton: some View {
        Button {
            let sample = Demo.sample(start: Date().addingTimeInterval(6 * 86400))
            store.add(sample)
        } label: {
            Label(tr("创建示例旅册"), systemImage: "book.closed")
                .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }.accessibilityIdentifier("addSample")
    }

    private func create() {
        if store.canAdd { path.append(.create) } else { store.showPaywall = true }
    }
}

private struct CountdownSeal: View {
    let trip: Trip
    let now: Date
    let size: CGFloat

    var body: some View {
        let days = Journey.daysUntil(trip.start, from: now, zoneID: trip.zoneID)
        ArtImage("Seal", template: true)
            .frame(width: size, height: size)
            .overlay {
                VStack(spacing: 0) {
                    if days > 1 {
                        Text(tr("还有")).font(.system(size: size * 0.235, weight: .bold))
                        Text(verbatim: fmt("%d天", days))
                            .font(.system(size: size * 0.29, weight: .heavy))
                            .monospacedDigit()
                    } else {
                        Text(verbatim: Journey.countdown(trip, now: now))
                            .font(.system(size: size * 0.235, weight: .bold))
                            .lineLimit(2)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.43)
                .multilineTextAlignment(.center)
                .frame(width: size * 0.64, height: size * 0.60)
            }
            .foregroundStyle(Palette.seal)
            .rotationEffect(.degrees(8))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: Journey.countdown(trip, now: now)))
    }
}
