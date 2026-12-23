import Foundation

/// One stretch of sleep data, as read from Apple Health.
struct SleepSample: Equatable, Sendable {
    enum Kind: Sendable { case asleep, inBed }

    var start: Date
    var end: Date
    var kind: Kind
}

/// A continuous sleep, with short wake-ups ignored.
struct SleepSession: Equatable, Sendable {
    var start: Date
    var end: Date
    var asleep: TimeInterval
}

enum SleepAnalyzer {
    /// Awake gaps up to this long do not end the night.
    static let maxGap: TimeInterval = 60 * 60
    /// Shorter sleeps are naps and never count as waking up for the day.
    static let minMainSleep: TimeInterval = 3 * 3600

    static func sessions(from samples: [SleepSample]) -> [SleepSession] {
        let asleep = union(samples.filter { $0.kind == .asleep })
        // "In bed" is only used where nothing says when the person was asleep.
        let inBed = union(samples.filter { $0.kind == .inBed }).filter { bed in
            !asleep.contains { $0.start < bed.end && $0.end > bed.start }
        }
        var sessions: [SleepSession] = []
        for part in (asleep + inBed).sorted(by: { $0.start < $1.start }) {
            let length = part.end.timeIntervalSince(part.start)
            if var last = sessions.last, part.start.timeIntervalSince(last.end) <= maxGap {
                last.end = max(last.end, part.end)
                last.asleep += length
                sessions[sessions.count - 1] = last
            } else {
                sessions.append(SleepSession(start: part.start, end: part.end, asleep: length))
            }
        }
        return sessions
    }

    /// Several devices can report the same night, so overlapping stretches are merged.
    private static func union(_ samples: [SleepSample]) -> [(start: Date, end: Date)] {
        var result: [(start: Date, end: Date)] = []
        for sample in samples.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if let last = result.last, sample.start <= last.end {
                result[result.count - 1].end = max(last.end, sample.end)
            } else {
                result.append((sample.start, sample.end))
            }
        }
        return result
    }

    /// The longest sleep that ended around the morning of each day.
    ///
    /// A day accepts sleeps ending from five hours before it usually starts, so an early
    /// alarm counts for the new day.
    static func mainSleeps(_ sessions: [SleepSession], schedule: SleepSchedule, timeZone: TimeZone) -> [DayKey: SleepSession] {
        let clock = DayClock(timeZone: timeZone, startOffset: schedule.dayStartOffset)
        var best: [DayKey: SleepSession] = [:]
        for session in sessions where session.asleep >= minMainSleep {
            let day = clock.day(containing: session.end.addingTimeInterval(5 * 3600))
            if let current = best[day], current.asleep >= session.asleep { continue }
            best[day] = session
        }
        return best
    }

    /// Usual hours from recent nights. Parts without enough nights keep their old value.
    static func learnedSchedule(from sleeps: [DayKey: SleepSession], current: SleepSchedule, timeZone: TimeZone) -> SleepSchedule {
        guard sleeps.count >= 5 else { return current }
        let clock = DayClock(timeZone: timeZone)
        var weekday: [Int] = [], weekend: [Int] = [], bedtimes: [Int] = []
        for (day, sleep) in sleeps {
            let wake = clock.minutes(of: sleep.end, on: day)
            if day.isWeekend { weekend.append(wake) } else { weekday.append(wake) }
            bedtimes.append(clock.minutes(of: sleep.start, on: day))
        }
        var result = current
        if weekday.count >= 3 { result.wakeWeekday = wrap(round5(percentile(weekday, 0.5))) }
        if weekend.count >= 2 { result.wakeWeekend = wrap(round5(percentile(weekend, 0.5))) }
        // The late side of bedtime, so a normal late night still fits the window.
        result.bedtime = wrap(round5(percentile(bedtimes, 0.8)))
        return result.isUsable ? result : current
    }

    private static func percentile(_ values: [Int], _ fraction: Double) -> Int {
        let sorted = values.sorted()
        let position = fraction * Double(sorted.count - 1)
        let low = Int(position), high = min(low + 1, sorted.count - 1)
        return Int((Double(sorted[low]) + (Double(sorted[high]) - Double(sorted[low])) * (position - Double(low))).rounded())
    }

    private static func round5(_ minutes: Int) -> Int { Int((Double(minutes) / 5).rounded()) * 5 }

    private static func wrap(_ minutes: Int) -> Int { ((minutes % 1440) + 1440) % 1440 }
}
