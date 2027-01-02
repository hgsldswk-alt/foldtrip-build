import ActivityKit
import WidgetKit
import SwiftUI

private struct DepartureEntry: TimelineEntry {
    let date: Date
    let trip: Trip?
    let unlocked: Bool
}

private struct DepartureProvider: TimelineProvider {
    func placeholder(in context: Context) -> DepartureEntry {
        let date = Date()
        let cal = Journey.calendar(TimeZone.current.identifier)
        let morning = cal.startOfDay(for: date)
        let today = TripDay(date: morning, stops: [
            Stop(minute: 585, title: tr("嵯峨野小火车"), transport: .train),
            Stop(minute: 720, title: tr("竹林午餐"), transport: .food),
            Stop(minute: 990, title: tr("桥边看晚霞"), transport: .walk)
        ])
        let trip = Trip(title: tr("京都赏樱小旅行"), days: [today])
        return DepartureEntry(date: date, trip: trip, unlocked: true)
    }

    private func read() -> [Trip] {
        guard WidgetCache.unlocked, let url = WidgetCache.url, let data = try? Data(contentsOf: url),
              let trips = try? JSONDecoder().decode([Trip].self, from: data) else { return [] }
        return trips
    }

    func getSnapshot(in context: Context, completion: @escaping (DepartureEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        let now = Date()
        completion(DepartureEntry(date: now, trip: WidgetCache.choice(from: read(), now: now),
                                  unlocked: WidgetCache.unlocked))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DepartureEntry>) -> Void) {
        let now = Date()
        let unlocked = WidgetCache.unlocked
        let trips = read()
        let end = now.addingTimeInterval(86400)
        var transitions = Set([now])
        for trip in trips {
            if let midnight = trip.calendar.dateInterval(of: .day, for: now)?.end { transitions.insert(midnight) }
            for event in Journey.schedule(trip) where event.date >= now && event.date < end {
                transitions.insert(event.date.addingTimeInterval(1))
            }
        }
        let dates = transitions.sorted()
        let entries = dates.prefix(60).map { time in
            DepartureEntry(date: time, trip: WidgetCache.choice(from: trips, now: time), unlocked: unlocked)
        }
        let refresh = dates.count > 60 ? dates[60] : end
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

private struct DepartureWidgetView: View {
    let entry: DepartureEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var home: Bool { family == .systemSmall || family == .systemMedium }
    private var target: URL? {
        if !entry.unlocked { return URL(string: "foldtrip://unlock") }
        if let trip = entry.trip { return URL(string: "foldtrip://today/" + trip.id.uuidString) }
        return URL(string: "foldtrip://shelf")
    }

    var body: some View {
        Group {
            if entry.unlocked, let trip = entry.trip {
                content(trip)
            } else {
                VStack(spacing: 5) {
                    if home {
                        book.frame(maxWidth: 132, maxHeight: 84)
                    } else {
                        train(18)
                    }
                    if entry.unlocked {
                        Text(tr("先做第一本"))
                    } else {
                        Label(tr("高级版"), systemImage: "lock.fill")
                    }
                }
                .font(.caption.bold()).minimumScaleFactor(0.5)
            }
        }
        .widgetURL(target)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .containerBackground(for: .widget) {
            if home && renderingMode == .fullColor {
                Palette.paper.overlay {
                    ArtImage("WidgetKraft", fill: true).opacity(scheme == .dark ? 0.12 : 0.86)
                }
            } else {
                Color.clear
            }
        }
    }

    private var book: some View {
        ArtImage("WidgetBook", fill: true)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(3).background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }

    private func train(_ size: CGFloat) -> some View {
        ArtImage("WidgetTrain").frame(width: size, height: size).accessibilityHidden(true)
    }

    @ViewBuilder private func content(_ trip: Trip) -> some View {
        let days = Journey.daysUntil(trip.start, from: entry.date, zoneID: trip.zoneID)
        let next = Journey.next(trip, now: entry.date)
        switch family {
        case .accessoryCircular:
            ZStack {
                Circle().stroke(lineWidth: 2).opacity(0.5)
                VStack(spacing: 0) {
                    train(18)
                    if days > 0 {
                        Text(String(days)).font(.title3.bold()).minimumScaleFactor(0.5)
                    } else {
                        Text(Journey.countdown(trip, now: entry.date)).font(.caption2.bold())
                            .lineLimit(1).minimumScaleFactor(0.4)
                    }
                }.padding(4)
            }.accessibilityLabel(Journey.countdown(trip, now: entry.date))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    train(16)
                    Text(tr("下一站"))
                    if let next, !trip.calendar.isDate(next.date, inSameDayAs: entry.date) {
                        Text(shortDate(next.date, trip.zoneID))
                    }
                }.font(.caption).lineLimit(1).minimumScaleFactor(0.65)
                if let next {
                    Label(next.stop.timeText + "  " + next.stop.title, systemImage: next.stop.transport.symbol)
                        .font(.headline).lineLimit(2).minimumScaleFactor(0.6)
                } else { Text(Journey.countdown(trip, now: entry.date)).font(.headline) }
            }
        case .systemMedium:
            medium(trip, highlight: next?.id)
        default:
            VStack(alignment: .leading, spacing: 3) {
                book.frame(maxWidth: .infinity, minHeight: 32, maxHeight: 66)
                Text(trip.title).font(.subheadline.bold()).minimumScaleFactor(0.68)
                Text(shortDate(trip.start, trip.zoneID)).font(.caption2.monospacedDigit())
                    .minimumScaleFactor(0.65)
                Text(Journey.countdown(trip, now: entry.date)).font(.title3.bold())
                    .foregroundStyle(Palette.red).minimumScaleFactor(0.5)
            }.foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
    }

    private func medium(_ trip: Trip, highlight: UUID?) -> some View {
        let day = trip.days.first { trip.calendar.isDate($0.date, inSameDayAs: entry.date) }
        let stops = day?.stops ?? []
        let index = stops.firstIndex(where: { $0.id == highlight }) ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                book.frame(width: 44, height: 32)
                Text(tr("今天行程")).foregroundStyle(Palette.red).layoutPriority(1)
                Spacer(minLength: 2)
                Text(trip.title)
            }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.66)
            Stitch()
            if stops.isEmpty {
                Text(Journey.countdown(trip, now: entry.date)).font(.title2.bold())
                Text(shortDate(trip.start, trip.zoneID)).font(.caption)
            } else {
                ForEach(Array(stops.dropFirst(max(0, min(index, stops.count - 3))).prefix(3))) { stop in
                    HStack {
                        Image(systemName: stop.transport.symbol).frame(width: 22)
                        Text(stop.timeText).monospacedDigit()
                        Text(stop.title)
                    }.lineLimit(1).minimumScaleFactor(0.75)
                        .font(.subheadline.weight(stop.id == highlight ? .bold : .regular))
                        .foregroundStyle(stop.id == highlight ? Palette.red : Palette.ink)
                }
            }
        }.foregroundStyle(Palette.ink)
    }
}

struct FoldTripWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FoldTripWidget", provider: DepartureProvider()) { entry in
            DepartureWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(tr("手作旅册")))
        .description(Text(tr("查看出发倒计时、今天行程或下一站。")))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

private struct NextStopActivity: Widget {
    private func train(_ side: CGFloat) -> some View {
        ArtImage("WidgetTrain").frame(width: side, height: side).accessibilityHidden(true)
    }

    private func destination(_ context: ActivityViewContext<TripActivity>) -> URL? {
        URL(string: "foldtrip://today/" + context.attributes.tripID.uuidString)
    }

    private func expired(_ context: ActivityViewContext<TripActivity>) -> Bool {
        context.isStale || context.state.departure <= .now
    }

    @ViewBuilder
    private func countdown(_ context: ActivityViewContext<TripActivity>) -> some View {
        if expired(context) {
            Image(systemName: "clock.badge.checkmark").accessibilityLabel(tr("倒计时已结束"))
        } else {
            Text(timerInterval: context.state.startedAt...context.state.departure, countsDown: true)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                .multilineTextAlignment(.trailing)
        }
    }

    private func headline(_ context: ActivityViewContext<TripActivity>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if expired(context) {
                Text(tr("倒计时已结束")).font(.headline)
            } else {
                Text(tr("下一站")).font(.caption.bold()).foregroundStyle(Palette.gold)
                Text(verbatim: context.state.title).font(.headline).privacySensitive()
            }
        }
        .lineLimit(2).minimumScaleFactor(0.7)
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivity.self) { context in
            HStack(spacing: 12) {
                train(36)
                headline(context)
                Spacer(minLength: 0)
                countdown(context).font(.title3.bold()).frame(width: 98, alignment: .trailing)
            }
            .padding(16)
            .foregroundStyle(.white)
            .activityBackgroundTint(Palette.midnight)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(destination(context))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { train(34) }
                DynamicIslandExpandedRegion(.trailing) {
                    countdown(context).font(.headline).frame(width: 90, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    headline(context).frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                train(20)
            } compactTrailing: {
                countdown(context).font(.caption.bold()).frame(width: 55, alignment: .trailing)
            } minimal: {
                train(20)
            }
            .widgetURL(destination(context))
            .keylineTint(Palette.gold)
        }
    }
}

@main
struct FoldTripWidgets: WidgetBundle {
    var body: some Widget {
        FoldTripWidget()
        NextStopActivity()
    }
}
