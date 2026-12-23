import Foundation

/// Usual sleep hours, in minutes after midnight. Used until the real wake-up time is known.
struct SleepSchedule: Codable, Equatable, Sendable {
    var wakeWeekday: Int
    var wakeWeekend: Int
    /// The late end of the usual bedtime. The night window closes here.
    var bedtime: Int

    static let windowMinutes = 300

    func wake(on day: DayKey) -> Int { day.isWeekend ? wakeWeekend : wakeWeekday }

    /// Bedtime in minutes from midnight of the day it ends. 2 AM becomes 26:00.
    func bedtime(on day: DayKey) -> Int {
        bedtime <= wake(on: day) ? bedtime + 1440 : bedtime
    }

    /// Middle of the usual sleep, where one brushing day turns into the next.
    var dayStartOffset: Int {
        let wake = min(wakeWeekday, wakeWeekend)
        let asleep = ((wake - bedtime) % 1440 + 1440) % 1440
        return wake - asleep / 2
    }

    /// At least two hours between bedtime and the earliest wake-up, and a sane range.
    var isUsable: Bool {
        let wake = min(wakeWeekday, wakeWeekend)
        let asleep = ((wake - bedtime) % 1440 + 1440) % 1440
        return (0..<1440).contains(wakeWeekday) && (0..<1440).contains(wakeWeekend)
            && (0..<1440).contains(bedtime) && asleep >= 120 && asleep <= 960
            && abs(wakeWeekday - wakeWeekend) <= 720
    }
}

enum WakeSource: String, Codable, Sendable {
    /// Not known yet; the usual hour is used.
    case usual
    /// The user pressed "I'm up".
    case tapped
    /// Read from sleep data in Apple Health.
    case health
    /// Corrected by hand, so sleep data no longer changes it.
    case edited

    var rank: Int {
        switch self {
        case .usual: return 0
        case .tapped: return 1
        case .health: return 2
        case .edited: return 3
        }
    }
}

/// What is known about one particular day.
struct DayFacts: Codable, Equatable, Sendable {
    var wake: Date?
    var wakeSource: WakeSource = .usual
    /// The user is going to bed early, so the night window opened at this moment.
    var nightOpenedAt: Date?
}

struct BrushWindow: Equatable, Sendable {
    var routine: Routine
    var opens: Date
    var closes: Date

    /// Brushing before the assumed wake-up time proves you are awake, so the morning has no
    /// lower limit. The night does: it must be within five hours of bedtime.
    func accepts(_ date: Date) -> Bool {
        date <= closes && (routine == .morning || date >= opens)
    }
}

enum RoutineState: Equatable, Sendable {
    /// Morning only: the usual wake-up hour has not come and no sleep data has arrived.
    case asleep(until: Date)
    case upcoming(opens: Date)
    case open(closes: Date)
    case done(onTime: Bool)
    case missed(closed: Date)
}

/// All the rules in one place, shared by the app, the widget and the reminders.
struct BrushEngine: Codable, Equatable, Sendable {
    var schedule: SleepSchedule
    var log = CompletionLog()
    /// Keyed by day text.
    var facts: [String: DayFacts] = [:]

    func facts(on day: DayKey) -> DayFacts { facts[day.description] ?? DayFacts() }

    func clock(_ timeZone: TimeZone) -> DayClock {
        var early: [DayKey: Date] = [:]
        for (text, fact) in facts {
            if let day = DayKey(text), let wake = fact.wake { early[day] = wake }
        }
        return DayClock(timeZone: timeZone, startOffset: schedule.dayStartOffset, earlyStarts: early)
    }

    func today(at now: Date, _ timeZone: TimeZone) -> DayKey { clock(timeZone).day(containing: now) }

    func wake(on day: DayKey, _ clock: DayClock) -> Date {
        facts(on: day).wake ?? clock.instant(on: day, minutes: schedule.wake(on: day))
    }

    func bedtime(on day: DayKey, _ clock: DayClock) -> Date {
        clock.instant(on: day, minutes: schedule.bedtime(on: day))
    }

    func window(_ routine: Routine, on day: DayKey, _ clock: DayClock) -> BrushWindow {
        let length = Double(SleepSchedule.windowMinutes) * 60
        switch routine {
        case .morning:
            let wake = wake(on: day, clock)
            return BrushWindow(routine: .morning, opens: wake, closes: wake.addingTimeInterval(length))
        case .night:
            let bed = bedtime(on: day, clock)
            var opens = bed.addingTimeInterval(-length)
            if let early = facts(on: day).nightOpenedAt { opens = min(opens, early) }
            return BrushWindow(routine: .night, opens: opens, closes: bed)
        }
    }

    func state(of routine: Routine, on day: DayKey, at now: Date, _ clock: DayClock) -> RoutineState {
        if log.remaining(routine, on: day).isEmpty { return .done(onTime: log.isOnTime(routine, on: day)) }
        let window = window(routine, on: day, clock)
        if now > window.closes { return .missed(closed: window.closes) }
        if now < window.opens {
            if routine == .night { return .upcoming(opens: window.opens) }
            if facts(on: day).wake == nil { return .asleep(until: window.opens) }
        }
        return .open(closes: window.closes)
    }

    /// True once today can no longer be perfect.
    func hasFailed(_ day: DayKey, at now: Date, _ clock: DayClock) -> Bool {
        Routine.allCases.contains { routine in
            if log.isOnTime(routine, on: day) { return false }
            if routine.tasks.contains(where: { log.mark($0, on: day) == .late }) { return true }
            return now > window(routine, on: day, clock).closes
        }
    }

    func streak(at now: Date, _ timeZone: TimeZone) -> StreakSummary {
        let clock = clock(timeZone)
        let today = clock.day(containing: now)
        return StreakSummary(log: log, today: today, todayFailed: hasFailed(today, at: now, clock))
    }

    /// The routine to show first.
    func focus(on day: DayKey, at now: Date, _ clock: DayClock) -> Routine {
        switch state(of: .morning, on: day, at: now, clock) {
        case .asleep, .open, .upcoming: return .morning
        case .done, .missed: return .night
        }
    }

    /// Records a wake-up time unless a more trustworthy one is already known.
    /// Returns true if anything changed.
    @discardableResult
    mutating func setWake(_ date: Date, source: WakeSource, on day: DayKey) -> Bool {
        var fact = facts(on: day)
        guard source.rank >= fact.wakeSource.rank, fact.wake != date || fact.wakeSource != source else { return false }
        fact.wake = date
        fact.wakeSource = source
        facts[day.description] = fact
        return true
    }

    /// Late marks become on time if new sleep data shows the window was still open.
    /// The reverse never happens: something counted as on time stays on time.
    static func upgraded(_ mark: CompletionLog.Mark, doneAt: Date, window: BrushWindow) -> CompletionLog.Mark {
        mark == .onTime || window.accepts(doneAt) ? .onTime : .late
    }

    /// Moments at which something on screen changes by itself, for the widget.
    func changeDates(after now: Date, days: Int, _ timeZone: TimeZone) -> [Date] {
        let clock = clock(timeZone)
        let today = clock.day(containing: now)
        var dates: Set<Date> = []
        for offset in 0..<days {
            let day = today.adding(days: offset)
            dates.insert(clock.start(of: day))
            for routine in Routine.allCases {
                let window = window(routine, on: day, clock)
                dates.insert(window.opens)
                dates.insert(window.closes.addingTimeInterval(1))
            }
        }
        return dates.filter { $0 > now }.sorted()
    }
}
