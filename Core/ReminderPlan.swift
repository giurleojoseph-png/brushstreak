import Foundation

struct ReminderSettings: Codable, Equatable, Sendable {
    var morningOn = true
    var nightOn = true
    /// First morning reminder, in minutes after waking up.
    var morningDelay = 10
    /// First night reminder, in minutes after the night window opens.
    var nightDelay = 60
    /// Extra reminders while a routine is unfinished. 0 turns them off.
    var followUpCount = 2
    var followUpMinutes = 60
    /// One last reminder shortly before a window closes.
    var lastCall = true

    static let maxFollowUps = 3
    static let lastCallMinutes = 45

    func isOn(_ routine: Routine) -> Bool { routine == .morning ? morningOn : nightOn }
    func delay(_ routine: Routine) -> Int { routine == .morning ? morningDelay : nightDelay }
}

struct PlannedNotification: Equatable, Sendable {
    enum Trigger: Equatable, Sendable {
        /// Repeats forever, with no need to open the app.
        case weekly(weekday: Int, hour: Int, minute: Int)
        /// Fires once, at a wall-clock time in whatever time zone the phone is in.
        case once(civil: DayKey, hour: Int, minute: Int)
    }

    var id: String
    var routine: Routine
    /// The brushing day a one-time notification belongs to. Nil for repeating ones.
    var day: DayKey?
    var title: String
    var body: String
    var trigger: Trigger
}

/// Sent as soon as sleep data shows the user is up, if no reminder has done that job yet.
struct WakeAlert: Equatable, Sendable {
    var day: DayKey
    var title: String
    var body: String
}

struct ReminderPlan: Equatable, Sendable {
    var notifications: [PlannedNotification]
    var wakeAlert: WakeAlert?
}

/// Decides which notifications iOS should be holding.
///
/// iOS keeps at most 64 pending local notifications per app and does not run the app when
/// one is delivered. The plan therefore has two layers:
///
/// 1. First reminders repeat weekly inside iOS at the usual hours, so they continue even if
///    the app is never opened again.
/// 2. Follow-ups and last calls must vanish once a routine is done, so they are one-time
///    notifications for the coming days. Marking a task done refreshes them.
///
/// A day that differs from the usual pattern, because a routine is already started or the
/// real wake-up time is known, gets its own one-time reminder. That weekday's repeating
/// reminder is swapped for one-time copies covering the following weeks, and the next
/// refresh restores the repeating version.
struct ReminderPlanner {
    static let idPrefix = "reminder."
    /// Below the system limit of 64, leaving room for the timer, test and wake alerts.
    static let capacity = 58
    static let horizonDays = 14
    static let substituteWeeks = 4

    let now: Date
    let engine: BrushEngine
    let settings: ReminderSettings
    let clock: DayClock
    private let timeText: (Date) -> String

    init(now: Date, timeZone: TimeZone, engine: BrushEngine, settings: ReminderSettings, locale: Locale = .current) {
        self.now = now
        self.engine = engine
        self.settings = settings
        clock = engine.clock(timeZone)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("jmm")
        timeText = { formatter.string(from: $0) }
    }

    static func plan(now: Date, timeZone: TimeZone, engine: BrushEngine, settings: ReminderSettings,
                     wakeAlertSentFor: DayKey? = nil, locale: Locale = .current) -> ReminderPlan {
        ReminderPlanner(now: now, timeZone: timeZone, engine: engine, settings: settings, locale: locale)
            .makePlan(wakeAlertSentFor: wakeAlertSentFor)
    }

    private func makePlan(wakeAlertSentFor: DayKey?) -> ReminderPlan {
        let today = clock.day(containing: now)
        var main: [PlannedNotification] = []
        var extras: [(date: Date, item: PlannedNotification)] = []

        for routine in Routine.allCases where settings.isOn(routine) {
            // The first coming week, one entry per weekday, starting at the next reminder
            // that has not fired yet.
            for offset in 0..<7 {
                var day = today.adding(days: offset)
                if usualFirst(routine, day) <= now { day = day.adding(days: 7) }
                let first = usualFirst(routine, day)
                let wall = clock.wallClock(first)
                if isUsual(routine, day) {
                    main.append(PlannedNotification(
                        id: "\(Self.idPrefix)main.\(routine.rawValue).w\(wall.civil.weekday)",
                        routine: routine, day: nil,
                        title: firstTitle(routine), body: firstBody(routine, day),
                        trigger: .weekly(weekday: wall.civil.weekday, hour: wall.hour, minute: wall.minute)))
                } else {
                    for week in 1...Self.substituteWeeks {
                        let target = day.adding(days: week * 7)
                        append(&main, "main", routine, target, at: usualFirst(routine, target),
                               title: firstTitle(routine), body: firstBody(routine, target))
                    }
                }
            }

            for offset in 0..<Self.horizonDays {
                let day = today.adding(days: offset)
                let left = engine.log.remaining(routine, on: day)
                guard !left.isEmpty else { continue }
                let window = engine.window(routine, on: day, clock)
                let first = window.opens.addingTimeInterval(Double(settings.delay(routine)) * 60)

                // Days that differ from the pattern get their own first reminder.
                if !isUsual(routine, day), first < window.closes {
                    append(&main, "main", routine, day, at: first,
                           title: firstTitle(routine), body: firstBody(routine, day))
                }

                let lastCall = window.closes.addingTimeInterval(-Double(ReminderSettings.lastCallMinutes) * 60)
                let quietFrom = settings.lastCall ? lastCall.addingTimeInterval(-600) : window.closes.addingTimeInterval(-300)
                if settings.followUpCount > 0 {
                    for number in 1...min(settings.followUpCount, ReminderSettings.maxFollowUps) {
                        let date = first.addingTimeInterval(Double(number * settings.followUpMinutes) * 60)
                        guard date <= quietFrom else { break }
                        append(&extras, "follow", routine, day, at: date, suffix: ".\(number)",
                               title: "\(routine.title) routine not finished",
                               body: "Still to do: \(names(left)). Finish by \(timeText(window.closes)).")
                    }
                }
                if settings.lastCall, lastCall > first {
                    append(&extras, "last", routine, day, at: lastCall,
                           title: "\(ReminderSettings.lastCallMinutes) minutes left",
                           body: "Still to do: \(names(left)). The \(routine.title.lowercased()) window closes at \(timeText(window.closes)).")
                }
            }
        }

        extras.sort { $0.date < $1.date }
        let room = max(0, Self.capacity - main.count)
        return ReminderPlan(notifications: main + extras.prefix(room).map(\.item),
                            wakeAlert: wakeAlertSentFor == today ? nil : wakeAlert(today))
    }

    // MARK: Pieces

    /// When the first reminder fires on an ordinary day, ignoring anything known about today.
    private func usualFirst(_ routine: Routine, _ day: DayKey) -> Date {
        let minutes: Int
        switch routine {
        case .morning: minutes = engine.schedule.wake(on: day) + settings.morningDelay
        case .night: minutes = engine.schedule.bedtime(on: day) - SleepSchedule.windowMinutes + settings.nightDelay
        }
        return clock.instant(on: day, minutes: minutes)
    }

    private func isUsual(_ routine: Routine, _ day: DayKey) -> Bool {
        let facts = engine.facts(on: day)
        let known = routine == .morning ? facts.wake != nil : facts.nightOpenedAt != nil
        return !known && engine.log.remaining(routine, on: day).count == routine.tasks.count
    }

    private func wakeAlert(_ today: DayKey) -> WakeAlert? {
        let facts = engine.facts(on: today)
        guard settings.morningOn, facts.wakeSource == .health, let wake = facts.wake, wake <= now else { return nil }
        let left = engine.log.remaining(.morning, on: today)
        let window = engine.window(.morning, on: today, clock)
        guard !left.isEmpty, window.closes.timeIntervalSince(now) > 15 * 60 else { return nil }
        // A planned reminder is still coming, so do not add a second one.
        guard wake.addingTimeInterval(Double(settings.morningDelay) * 60) <= now else { return nil }
        // The usual reminder already arrived after the real wake-up.
        let usual = usualFirst(.morning, today)
        if usual >= wake, usual <= now { return nil }
        return WakeAlert(day: today, title: "Good morning. Your 5 hours started",
                         body: "You woke at \(timeText(wake)). Still to do: \(names(left)). Finish by \(timeText(window.closes)).")
    }

    private func item(_ kind: String, _ routine: Routine, _ day: DayKey, at date: Date, suffix: String,
                      title: String, body: String) -> PlannedNotification {
        let wall = clock.wallClock(date)
        return PlannedNotification(id: "\(Self.idPrefix)\(kind).\(routine.rawValue).\(day)\(suffix)",
                                   routine: routine, day: day, title: title, body: body,
                                   trigger: .once(civil: wall.civil, hour: wall.hour, minute: wall.minute))
    }

    private func append(_ list: inout [PlannedNotification], _ kind: String, _ routine: Routine, _ day: DayKey,
                        at date: Date, title: String, body: String) {
        guard date > now else { return }
        list.append(item(kind, routine, day, at: date, suffix: "", title: title, body: body))
    }

    private func append(_ list: inout [(date: Date, item: PlannedNotification)], _ kind: String, _ routine: Routine,
                        _ day: DayKey, at date: Date, suffix: String = "", title: String, body: String) {
        guard date > now else { return }
        list.append((date, item(kind, routine, day, at: date, suffix: suffix, title: title, body: body)))
    }

    private func firstTitle(_ routine: Routine) -> String {
        routine == .morning ? "Morning brush and floss" : "Night brush and floss"
    }

    private func firstBody(_ routine: Routine, _ day: DayKey) -> String {
        let window = engine.window(routine, on: day, clock)
        let left = engine.log.remaining(routine, on: day)
        if left.count == 1 { return "Still to do: \(names(left)). Finish by \(timeText(window.closes))." }
        return "Finish by \(timeText(window.closes)) to keep your streak."
    }

    private func names(_ tasks: [DentalTask]) -> String {
        tasks.map { $0.title.lowercased() }.joined(separator: " and ")
    }
}

/// Decides which day a tapped notification action should count for.
enum ActionResolver {
    /// Returns nil when the reminder is from another day, because then nobody can know which
    /// day the user means.
    static func day(reminderDay: DayKey, now: Date, clock: DayClock) -> DayKey? {
        let today = clock.day(containing: now)
        // Equal is the normal case; later happens after flying west over the date line.
        return reminderDay >= today ? reminderDay : nil
    }
}
