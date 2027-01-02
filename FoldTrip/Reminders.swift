import BackgroundTasks
import UserNotifications
import Foundation

enum Reminders {
    struct Notice {
        var date: Date
        var title: String
        var body: String
        var id: String
    }

    static func plan(_ library: Library, now: Date) -> [Notice] {
        var notices: [Notice] = []
        for trip in library.trips where trip.departureReminder || trip.stopReminder {
            let key = trip.id.uuidString
            if trip.departureReminder,
               let prior = trip.calendar.date(byAdding: .day, value: -1, to: trip.start),
               let time = Journey.at(1200, on: prior, in: trip.calendar), time > now {
                notices.append(Notice(date: time, title: trip.title, body: tr("明天出发，别忘了核对持物清单。"), id: key))
            }
            if trip.stopReminder {
                for entry in Journey.schedule(trip) {
                    let date = entry.date.addingTimeInterval(-600)
                    guard date > now else { continue }
                    let message = [entry.stop.timeText, entry.stop.title, entry.stop.place]
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                    notices.append(Notice(date: date, title: trip.title, body: message,
                                          id: key + entry.id.uuidString))
                }
            }
        }
        return Array(notices.sorted { $0.date < $1.date }.prefix(64))
    }

    static func refresh(_ data: Library) async throws {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        try Task.checkCancellation()
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            center.removeAllPendingNotificationRequests()
            return
        }
        let plan = plan(data, now: Date())
        let wanted = Set(plan.map(\.id))
        let existing = await center.pendingNotificationRequests()
        try Task.checkCancellation()
        center.removePendingNotificationRequests(withIdentifiers: existing.map(\.identifier).filter { !wanted.contains($0) })
        for item in plan {
            try Task.checkCancellation()
            if let request = existing.first(where: { $0.identifier == item.id }),
               request.content.title == item.title, request.content.body == item.body,
               let trigger = request.trigger as? UNCalendarNotificationTrigger,
               trigger.nextTriggerDate() == item.date { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            var components = cal.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            components.calendar = cal
            components.timeZone = cal.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
        }
    }
}

enum Maintenance {
    static let identifier = "com.hgsldswk.foldtrip.daily"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Calendar.current.dateInterval(of: .day, for: Date())?.end
        try? BGTaskScheduler.shared.submit(request)
    }

    static func run() async {
        schedule()
        let repo = Repository.local
        try? repo.snapshot()
        if let library = try? repo.read() { try? await Reminders.refresh(library) }
    }
}
