import Foundation
import UserNotifications

/// Turns the pure `ReminderPlanner` output into real iOS notifications.
@MainActor
final class NotificationService {
    nonisolated static let routineKey = "routine"
    nonisolated static let dayKey = "day"
    nonisolated static let fingerprintKey = "fingerprint"
    nonisolated static let timerID = "timer.finished"
    nonisolated static let testID = "test.reminder"
    nonisolated static let wakePrefix = "wake."

    enum Action {
        static let both = "DONE_BOTH"
        static let brush = "DONE_BRUSH"
        static let floss = "DONE_FLOSS"
    }

    private enum Category {
        static let reminder = "ROUTINE_REMINDER"
        static let timer = "TIMER_FINISHED"
    }

    struct Status: Equatable {
        var authorization: UNAuthorizationStatus = .notDetermined
        var pendingCount = 0
        var next: Date?
        var error: String?

        var isAllowed: Bool {
            authorization == .authorized || authorization == .provisional || authorization == .ephemeral
        }
    }

    private let center = UNUserNotificationCenter.current()
    private var lastSync: Task<Status, Never>?

    /// The actions have no `.foreground` option, so they work without opening the app.
    nonisolated static func registerCategories() {
        let both = UNNotificationAction(identifier: Action.both, title: "Both done", options: [])
        let brush = UNNotificationAction(identifier: Action.brush, title: "Brushed", options: [])
        let floss = UNNotificationAction(identifier: Action.floss, title: "Flossed", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Category.reminder, actions: [both, brush, floss], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Category.timer, actions: [brush], intentIdentifiers: [], options: []),
        ])
    }

    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Makes the pending notifications match `plan`. Calls run one after another, so two
    /// quick changes cannot interleave and leave stale reminders behind.
    func sync(_ plan: [PlannedNotification]) async -> Status {
        let previous = lastSync
        let task = Task { () -> Status in
            _ = await previous?.value
            return await self.apply(plan)
        }
        lastSync = task
        return await task.value
    }

    private func apply(_ plan: [PlannedNotification]) async -> Status {
        var status = Status()
        status.authorization = await center.notificationSettings().authorizationStatus
        guard status.isAllowed else { return status }

        let pending = await center.pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(ReminderPlanner.idPrefix) }
        var current: [String: String] = [:]
        for request in pending {
            current[request.identifier] = request.content.userInfo[Self.fingerprintKey] as? String ?? ""
        }

        // Unchanged reminders are left alone, so an interrupted sync loses as little as possible.
        let wanted = Set(plan.map(\.id))
        let obsolete = current.keys.filter { !wanted.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: Array(obsolete)) }

        for item in plan where current[item.id] != Self.fingerprint(item) {
            do {
                try await center.add(Self.request(for: item))
            } catch {
                status.error = error.localizedDescription
            }
        }

        let scheduled = await center.pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(ReminderPlanner.idPrefix) }
        status.pendingCount = scheduled.count
        status.next = scheduled.compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }.min()
        if status.error == nil, scheduled.count < plan.count {
            status.error = "iOS accepted \(scheduled.count) of \(plan.count) reminders."
        }
        return status
    }

    private static func fingerprint(_ item: PlannedNotification) -> String {
        "\(item.trigger)|\(item.title)|\(item.body)"
    }

    private static func content(_ title: String, _ body: String, routine: Routine, day: DayKey?, category: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        content.threadIdentifier = routine.rawValue
        var info = [routineKey: routine.rawValue]
        if let day { info[dayKey] = day.description }
        content.userInfo = info
        return content
    }

    private static func request(for item: PlannedNotification) -> UNNotificationRequest {
        let content = content(item.title, item.body, routine: item.routine, day: item.day, category: Category.reminder)
        content.userInfo[fingerprintKey] = fingerprint(item)

        // No time zone is set on purpose: iOS then uses the phone's current local time.
        var parts = DateComponents()
        let repeats: Bool
        switch item.trigger {
        case let .weekly(weekday, hour, minute):
            parts.weekday = weekday
            parts.hour = hour
            parts.minute = minute
            repeats = true
        case let .once(civil, hour, minute):
            parts.calendar = Calendar(identifier: .gregorian)
            parts.year = civil.year
            parts.month = civil.month
            parts.day = civil.day
            parts.hour = hour
            parts.minute = minute
            repeats = false
        }
        return UNNotificationRequest(identifier: item.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: repeats))
    }

    /// Clears delivered reminders that are finished or too old to act on.
    func clearDelivered(where shouldClear: (Routine, _ day: DayKey?, _ deliveredAt: Date) -> Bool) async {
        let ids = await center.deliveredNotifications().compactMap { note -> String? in
            let request = note.request
            guard request.identifier.hasPrefix(ReminderPlanner.idPrefix) || request.identifier.hasPrefix(Self.wakePrefix),
                  let name = request.content.userInfo[Self.routineKey] as? String,
                  let routine = Routine(rawValue: name) else { return nil }
            let day = (request.content.userInfo[Self.dayKey] as? String).flatMap { DayKey($0) }
            return shouldClear(routine, day, note.date) ? request.identifier : nil
        }
        if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
    }

    // MARK: One-off notifications

    /// Installing a renewed copy moves these, because they keep the same names.
    func scheduleRenewal(_ expiry: Date, now: Date) async {
        for notice in InstallExpiry.notices(for: expiry, now: now) {
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, notice.date.timeIntervalSince(now)), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: trigger))
        }
    }

    /// Returns false if iOS did not take it, so the caller can try again later.
    func send(_ alert: WakeAlert) async -> Bool {
        let content = Self.content(alert.title, alert.body, routine: .morning, day: alert.day, category: Category.reminder)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: Self.wakePrefix + alert.day.description, content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    func scheduleTimer(after seconds: TimeInterval, routine: Routine, day: DayKey) {
        let content = Self.content("Two minutes done", "Nice brushing. Floss next.", routine: routine, day: day, category: Category.timer)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        center.add(UNNotificationRequest(identifier: Self.timerID, content: content, trigger: trigger)) { _ in }
    }

    func cancelTimer() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.timerID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.timerID])
    }

    func scheduleTest(routine: Routine, day: DayKey) async throws {
        let content = Self.content("Test: \(routine.title.lowercased()) reminder",
                                   "Touch and hold to try the buttons. They log real tasks for today.",
                                   routine: routine, day: day, category: Category.reminder)
        try await center.add(UNNotificationRequest(
            identifier: Self.testID, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)))
    }

    func notify(_ title: String, _ body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        try? await center.add(UNNotificationRequest(identifier: "notice", content: content, trigger: nil))
    }
}
