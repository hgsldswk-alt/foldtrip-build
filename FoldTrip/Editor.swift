import SwiftUI

struct TripEditor: View {
    @Binding var trip: Trip
    @Binding var path: [Route]
    @EnvironmentObject private var store: TripStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: UUID?
    @State private var editing: TripStore.StopEdit?
    @State private var deleting: (day: TripDay, target: TripStore.TripTarget)?
    @State private var copied = false
    @State private var mode: EditMode = .inactive

    private var index: Int { trip.days.firstIndex { $0.id == selected } ?? 0 }
    private var current: TripDay { trip.days[index] }
    private var headerLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                     : AnyLayout(HStackLayout(spacing: 12))
    }

    var body: some View {
        let day = current
        let target = store.target(for: trip.id)
        List {
            header
                .listRowInsets(EdgeInsets(top: 10, leading: 18, bottom: 4, trailing: 18))
                .listRowSeparator(.hidden).listRowBackground(Color.clear)
            daySelector
                .listRowInsets(EdgeInsets(top: 12, leading: 18, bottom: 4, trailing: 0))
                .listRowSeparator(.hidden).listRowBackground(Color.clear)
            HStack {
                Text(shortDate(current.date, trip.zoneID)).font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                Button(mode.isEditing ? tr("完成") : tr("排序")) {
                    withAnimation { mode = mode.isEditing ? .inactive : .active }
                }.buttonStyle(.borderless).disabled(!mode.isEditing && current.stops.count < 2)
                Menu {
                    Button(tr("增加一天"), action: appendDay)
                    Button(tr("删除这一天"), role: .destructive) { deleting = (day, target) }.disabled(trip.days.count == 1)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                }.accessibilityLabel(tr("管理日期"))
            }.listRowSeparator(.hidden).listRowBackground(Color.clear)
            if current.stops.isEmpty {
                VStack(spacing: 12) {
                    StickerArt(kind: .map).frame(width: 90, height: 90).accessibilityHidden(true)
                    Text(tr("这一天还是空白页")).font(.headline)
                    Button { path.append(.book(trip.id, .paste)) } label: {
                        Label(tr("粘贴成行程"), systemImage: "doc.on.clipboard")
                    }.buttonStyle(.borderless)
                }.frame(maxWidth: .infinity).paperCard().listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            stopRows
        }
        .environment(\.editMode, $mode)
        .onChange(of: current.id) { _, _ in mode = .inactive }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .frame(maxWidth: 756).frame(maxWidth: .infinity)
        .background { KraftBackground() }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button {
                    editing = TripStore.StopEdit(target: target, day: day, currency: trip.currency)
                } label: {
                    Label(tr("添加行程"), systemImage: "plus")
                }.buttonStyle(TicketButton(fill: store.accent)).accessibilityIdentifier("addStop")
                NavigationLink(value: Route.book(trip.id, .pages)) {
                    Label(tr("折页预览"), systemImage: "book.pages")
                }.buttonStyle(TicketButton(fill: Palette.ocean))
            }.frame(maxWidth: 720).padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity).background(.regularMaterial)
        }
        .navigationTitle(tr("编辑行程")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink {
                    TripForm(editing: trip, target: store.target(for: trip.id))
                } label: { Image(systemName: "pencil") }.accessibilityLabel(tr("封面与日期"))
                NavigationLink(value: Route.book(trip.id, .share)) {
                    Image(systemName: "square.and.arrow.up")
                }.accessibilityLabel(tr("分享"))
            }
        }
        .sheet(item: $editing) { edit in
            NavigationStack {
                StopForm(stop: edit.stop, currency: edit.currency) { updated in
                    store.saveStop(updated, edit: edit)
                }
            }
        }
        .confirmationDialog(tr("删除这一天的全部行程？"), isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { pending in
            Button(tr("删除这一天"), role: .destructive) {
                guard let next = store.removeDay(pending.day, from: pending.target) else {
                    store.problem = tr("行程已更改或删除，操作未生效。请重新核对。")
                    return
                }
                selected = next
            }
        }
        .sensoryFeedback(.success, trigger: copied) { _, _ in store.settings.haptics }
    }

    private var stopRows: some View {
        let sourceDay = current
        let book = store.target(for: trip.id)
        return ForEach(sourceDay.stops) { stop in
            let edit = TripStore.StopEdit(target: book, day: sourceDay, currency: trip.currency, existing: stop)
            StopTicket(stop: stop, currency: trip.currency, edit: { editing = edit }) {
                Button(tr("编辑")) { editing = edit }
                Menu(tr("复制到另一天")) {
                    ForEach(Array(trip.days.enumerated()), id: \.element.id) { offset, day in
                        if day.id != current.id {
                            Button(fmt("第 %d 天", offset + 1) + " · " + shortDate(day.date, trip.zoneID)) {
                                guard let destination = trip.days.firstIndex(where: { $0.id == day.id && $0.date == day.date }),
                                      current.id == sourceDay.id, current.stops.contains(stop) else { return }
                                var copy = stop
                                copy.id = UUID()
                                trip.days[destination].stops.append(copy)
                                copied.toggle()
                                selected = day.id
                            }
                        }
                    }
                    Button(tr("复制到新的一天")) {
                        guard current.id == sourceDay.id, current.stops.contains(stop) else { return }
                        var copy = stop
                        copy.id = UUID()
                        appendDay(initial: [copy])
                    }
                }
                Button(tr("删除"), role: .destructive) { remove(stop, from: sourceDay.id) }
            }
            .listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 17, bottom: 5, trailing: 17))
            .swipeActions { Button(tr("删除"), role: .destructive) { remove(stop, from: sourceDay.id) } }
        }
        .onMove { source, target in
            guard current == sourceDay, source.allSatisfy(sourceDay.stops.indices.contains),
                  (0...sourceDay.stops.count).contains(target) else { return }
            trip.days[index].stops.move(fromOffsets: source, toOffset: target)
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            headerLayout {
                DeskBook(trip: trip, thumbnail: true)
                    .frame(width: 110, height: 77)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(trip.title).font(.title3.bold())
                        .foregroundStyle(Palette.ink)
                    Text(durationText(trip.days.count) + " · " + trip.style.label)
                        .font(.caption.bold()).foregroundStyle(Palette.muted)
                    Button { path.append(.book(trip.id, .paste)) } label: {
                        Label(tr("粘贴成行程"), systemImage: "doc.on.clipboard").font(.subheadline.bold())
                    }.buttonStyle(.borderless).tint(Palette.red).accessibilityIdentifier("pastePlan")
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }.padding(.vertical, 5)
            Stitch()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                    count: typeSize.isAccessibilitySize ? 2 : 4)) {
                shortcut(.today, .train, tr("当天"))
                shortcut(.pack, .suitcase, tr("持物"))
                shortcut(.split, .ramen, tr("分账"))
                shortcut(.memory, .camera, tr("回忆"))
            }
        }.paperCard()
    }

    @ViewBuilder
    private func shortcut(_ page: SectionPage, _ kind: StickerKind, _ title: String) -> some View {
        let locked = (page == .split || page == .memory) && !store.hasPro
        let label = VStack(spacing: 3) {
            StickerArt(kind: kind).frame(width: 42, height: 42).accessibilityHidden(true)
            Text(title).font(.caption.bold()).multilineTextAlignment(.center).foregroundStyle(Palette.ink)
        }
        if locked {
            Button { store.showPaywall = true } label: {
                label.overlay(alignment: .topTrailing) {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(Palette.red)
                }
            }.buttonStyle(.borderless)
        } else {
            Button { path.append(.book(trip.id, page)) } label: { label }.buttonStyle(.borderless)
        }
    }

    private var daySelector: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(trip.days.enumerated()), id: \.element.id) { offset, day in
                        Button { selected = day.id } label: {
                            Text(fmt("第 %d 天", offset + 1)).font(.subheadline.bold())
                                .foregroundStyle(current.id == day.id ? Color.white : Palette.ink)
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(current.id == day.id ? Palette.ocean : Palette.card,
                                            in: RoundedRectangle(cornerRadius: 11))
                        }.buttonStyle(.plain).id(day.id)
                    }
                    Button(action: appendDay) { Image(systemName: "plus.circle.fill").frame(width: 44, height: 44) }
                        .buttonStyle(.borderless).accessibilityLabel(tr("增加一天"))
                }.padding(.trailing)
            }
            .onChange(of: current.id) { _, id in
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func appendDay() { appendDay(initial: []) }

    private func appendDay(initial: [Stop]) {
        guard let last = trip.days.last, let next = trip.calendar.date(byAdding: .day, value: 1, to: last.date)
        else { return }
        let day = TripDay(date: next, stops: initial)
        trip.days.append(day)
        selected = day.id
    }

    private func remove(_ stop: Stop, from dayID: UUID) {
        guard current.id == dayID, let row = current.stops.firstIndex(of: stop) else { return }
        trip.days[index].stops.remove(at: row)
    }
}

struct MapLink: View {
    let place: String
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button {
            var parts = URLComponents()
            parts.scheme = "maps"
            parts.host = ""
            parts.queryItems = [URLQueryItem(name: "q", value: place)]
            if let url = parts.url { openURL(url) }
        } label: {
            Label(place, systemImage: "mappin.and.ellipse").font(.subheadline.weight(.medium))
        }.buttonStyle(.borderless).accessibilityHint(tr("在地图中打开"))
    }
}

private struct StopTicket<Actions: View>: View {
    let stop: Stop
    let currency: String
    let edit: () -> Void
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 5) {
                Image(systemName: stop.transport.symbol).font(.title3)
                Text(stop.timeText.replacingOccurrences(of: "–", with: "\n"))
                    .font(.system(.subheadline, design: .monospaced).bold())
            }.foregroundStyle(Palette.blue).frame(minWidth: 58)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Button(action: edit) {
                    Text(stop.title).font(.headline).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Palette.ink)
                }.buttonStyle(.plain)
                if !stop.place.isEmpty { MapLink(place: stop.place).foregroundStyle(Palette.blue) }
                if !stop.note.isEmpty { Text(stop.note).font(.footnote).foregroundStyle(Palette.muted) }
                if stop.cents > 0 {
                    Text(money(stop.cents, currency)).font(.caption.bold()).foregroundStyle(Palette.red)
                }
            }
            Menu { actions() } label: {
                Image(systemName: "ellipsis").frame(width: 32, height: 35)
            }.buttonStyle(.borderless).accessibilityLabel(tr("更多操作"))
        }.paperCard()
    }
}
