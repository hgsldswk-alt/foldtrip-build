import SwiftUI

struct SharedItinerary: Identifiable {
    let book: Trip
    var id: UUID { book.id }

    init(_ source: Trip) {
        let days = source.days.map { day in
            TripDay(date: day.date, stops: day.stops.map { stop in
                Stop(minute: stop.minute, endMinute: stop.endMinute, title: stop.title,
                     place: stop.place, transport: stop.transport)
            })
        }
        book = Trip(title: source.title, zoneID: source.zoneID, currency: "USD", days: days)
    }

    func package() throws -> SharePackage {
        try SharePackage(data: Archive(trip: book).encoded(), filename: "FoldTrip-Itinerary.foldtrip")
    }
}

struct ItineraryPreview: View {
    let copy: SharedItinerary
    @Environment(\.dismiss) private var dismiss
    @State private var package: SharePackage?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: copy.book.title).font(.title2.bold()).accessibilityIdentifier("routeTitle")
                        Text(verbatim: copy.book.zoneID).font(.subheadline).foregroundStyle(Palette.muted)
                        Label(tr("标题、站名和地点会原样发送，请检查是否有私人信息。"), systemImage: "eye.fill")
                            .font(.callout).foregroundStyle(Palette.ocean)
                    }.frame(maxWidth: .infinity, alignment: .leading).paperCard()
                    ForEach(copy.book.days) { day in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(day.date, style: .date).font(.headline).foregroundStyle(Palette.red)
                            if day.stops.isEmpty {
                                Text(tr("当天没有站点")).foregroundStyle(Palette.muted)
                            }
                            ForEach(day.stops) { stop in
                                Divider()
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(stop.transport.label, systemImage: stop.transport.symbol)
                                        .font(.subheadline.bold()).foregroundStyle(Palette.ocean)
                                    if stop.minute != nil || stop.endMinute != nil {
                                        Text(verbatim: (stop.minute.map(clockText) ?? "—") +
                                             (stop.endMinute.map { " – " + clockText($0) } ?? ""))
                                            .font(.body.monospacedDigit())
                                    }
                                    Text(verbatim: stop.title).font(.body.bold())
                                    if !stop.place.isEmpty {
                                        Text(verbatim: stop.place).foregroundStyle(Palette.muted)
                                    }
                                }.accessibilityElement(children: .combine)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).paperCard()
                    }
                }
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: 640).padding(20).frame(maxWidth: .infinity)
            }
            .environment(\.timeZone, copy.book.calendar.timeZone)
            .background { KraftBackground() }
            .navigationTitle(tr("只分享行程")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("取消")) { dismiss() }.accessibilityIdentifier("cancelItinerary")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard package == nil else { return }
                    do { package = try copy.package() } catch { failed = true }
                } label: {
                    Label(tr("分享行程文件"), systemImage: "square.and.arrow.up")
                        .font(.headline).frame(maxWidth: 600, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(Palette.ocean).foregroundStyle(.white)
                .accessibilityIdentifier("confirmItinerary")
                .padding(.horizontal).padding(.vertical, 8).frame(maxWidth: .infinity).background(.regularMaterial)
            }
            .sheet(item: $package) { SystemShare(package: $0) }
            .alert(tr("导出失败，请检查储存空间。"), isPresented: $failed) {
                Button(tr("取消"), role: .cancel) {}
            }
        }
    }
}
