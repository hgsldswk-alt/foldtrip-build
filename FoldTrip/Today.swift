import ActivityKit
import SwiftUI

@MainActor
enum TripActivityController {
    static let horizon: TimeInterval = 8 * 60 * 60

    static func current(_ tripID: UUID) -> Activity<TripActivity>? {
        Activity<TripActivity>.activities.first {
            $0.attributes.tripID == tripID && $0.activityState == .active
        }
    }

    private static func label(_ stop: Stop) -> String {
        String(decoding: stop.title.utf8.prefix(320), as: UTF8.self)
    }

    static func start(_ trip: Trip) throws -> Activity<TripActivity>? {
        guard Launch.demo == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        if let active = current(trip.id) { return active }
        let now = Date()
        guard let next = Journey.next(trip, now: now), next.date > now,
              next.date.timeIntervalSince(now) < horizon else { return nil }
        let attributes = TripActivity(tripID: trip.id, stopID: next.id)
        let state = TripActivity.ContentState(title: label(next.stop), startedAt: now, departure: next.date)
        return try Activity<TripActivity>.request(
            attributes: attributes, content: ActivityContent(state: state, staleDate: next.date), pushType: nil
        )
    }

    static func reconcile(_ trips: [Trip]) {
        guard Launch.demo == nil else { return }
        let now = Date()
        for activity in Activity<TripActivity>.activities {
            let state = activity.content.state
            guard activity.activityState == .active, state.departure > now,
                  let trip = trips.first(where: { $0.id == activity.attributes.tripID }),
                  let next = Journey.next(trip, now: now), next.id == activity.attributes.stopID,
                  next.date == state.departure, label(next.stop) == state.title else {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
                continue
            }
        }
    }
}

struct TodayView: View {
    @EnvironmentObject private var store: TripStore
    @Environment(\.scenePhase) private var phase
    @Binding var trip: Trip
    @State private var activity: Activity<TripActivity>?
    @State private var stopping = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let now = store.isDemo ? Demo.now : tick.date
            let next = Journey.next(trip, now: now)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    nextCard(next, now: now)
                    timetable(now: now, highlight: next?.id)
                    VStack(alignment: .leading, spacing: 12) {
                        if !store.isDemo, let next {
                            activityControl(next, now: now)
                            Stitch()
                        }
                        Toggle(tr("出发前夜 20:00 提醒"), isOn: option(\.departureReminder))
                        Stitch()
                        Toggle(tr("提前 10 分钟提醒下一项"), isOn: option(\.stopReminder))
                        Text(tr("按目的地时间提醒，最多安排最近 64 条。"))
                            .font(.footnote).foregroundStyle(Palette.muted)
                    }.foregroundStyle(Palette.ink).tint(Palette.ocean).paperCard()
                }
                .frame(maxWidth: 680).padding(18).frame(maxWidth: .infinity)
            }
            .onChange(of: next?.id, initial: true) { _, _ in
                guard !store.isDemo else { return }
                TripActivityController.reconcile(store.trips)
                activity = TripActivityController.current(trip.id)
            }
        }
        .background { KraftBackground() }
        .onChange(of: phase) { _, value in
            if !store.isDemo, value == .active { activity = TripActivityController.current(trip.id) }
        }
        .task(id: activity?.id) {
            guard let tracked = activity else { return }
            for await state in tracked.activityStateUpdates {
                guard !Task.isCancelled, activity?.id == tracked.id else { return }
                if state != .active {
                    activity = nil
                    if state == .stale { await tracked.end(nil, dismissalPolicy: .immediate) }
                    return
                }
            }
        }
        .navigationTitle(trip.title).navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func activityControl(_ next: TimedStop, now: Date) -> some View {
        if let active = activity {
            Button {
                stopping = true
                Task {
                    await active.end(nil, dismissalPolicy: .immediate)
                    if activity?.id == active.id { activity = nil }
                    stopping = false
                }
            } label: {
                Label(tr("停止锁屏倒计时"), systemImage: "stop.circle")
            }
            .disabled(stopping).foregroundStyle(Palette.red)
        } else if next.date.timeIntervalSince(now) < TripActivityController.horizon {
            Button {
                activity = try? TripActivityController.start(trip)
                if activity == nil { store.problem = tr("无法开启实时活动，请检查系统设置。") }
            } label: {
                Label(tr("锁屏显示下一站"), systemImage: "lock.rectangle")
            }
            .disabled(stopping).foregroundStyle(Palette.blue)
        } else {
            Text(tr("距离下一站不足 8 小时时可开启锁屏倒计时。"))
                .font(.footnote).foregroundStyle(Palette.muted)
        }
    }

    private func nextCard(_ next: TimedStop?, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(tr("下一站"), systemImage: "location.north.fill").font(.headline)
                Spacer()
                Text(trip.zoneID).font(.caption.monospaced())
            }.foregroundStyle(Palette.gold)
            if let next {
                let remaining = max(0, Int(next.date.timeIntervalSince(now).rounded(.up)))
                Text(next.stop.title).font(.largeTitle.bold())
                Text(shortDate(next.date, trip.zoneID) + "  ·  " + next.stop.timeText).font(.headline)
                if !next.stop.place.isEmpty { MapLink(place: next.stop.place).tint(Color.white) }
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        if remaining >= 86400 { Text(durationText(remaining / 86400)).font(.headline) }
                        Text(clock(remaining))
                            .font(.system(size: 46, weight: .bold, design: .monospaced)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.48).contentTransition(.numericText())
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(tr("倒计时") + " " + timer(remaining))
                    Spacer(minLength: 6)
                    StickerArt(kind: .train).frame(width: 74, height: 74).rotationEffect(.degrees(-8))
                        .accessibilityHidden(true)
                }
                if !next.stop.note.isEmpty { Text(next.stop.note).font(.callout) }
            } else {
                Text(tr("没有待出发的定时行程")).font(.title2.bold())
                Text(Journey.countdown(trip, now: now)).font(.headline)
            }
        }.foregroundStyle(Color.white).padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                Palette.midnight.overlay {
                    ArtImage("Cloth", fill: true).blendMode(.multiply).accessibilityHidden(true)
                }
                .compositingGroup()
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.16), radius: 8, y: 6)
            }
    }

    private func timetable(now: Date, highlight: UUID?) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(tr("今天行程")).font(.title3.bold())
            if let day = trip.days.first(where: { trip.calendar.isDate($0.date, inSameDayAs: now) }),
               !day.stops.isEmpty {
                ForEach(day.stops) { stop in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: stop.transport.symbol).frame(width: 24)
                        Text(stop.timeText).monospacedDigit()
                        Text(stop.title).fontWeight(stop.id == highlight ? .bold : .regular)
                    }
                    .foregroundStyle(stop.id == highlight ? Palette.red : Palette.ink)
                }
            } else { Text(tr("今天留给自由散步")).foregroundStyle(Palette.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Palette.ink).paperCard()
    }

    private func timer(_ seconds: Int) -> String {
        let prefix = seconds >= 86400 ? durationText(seconds / 86400) + " " : ""
        return prefix + clock(seconds)
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d:%02d", seconds / 3600 % 24, seconds / 60 % 60, seconds % 60)
    }

    private func option(_ key: WritableKeyPath<Trip, Bool>) -> Binding<Bool> {
        Binding(get: { trip[keyPath: key] }, set: { value in
            if !value { trip[keyPath: key] = false; return }
            Task {
                if await store.allowNotifications() { trip[keyPath: key] = true }
            }
        })
    }
}
