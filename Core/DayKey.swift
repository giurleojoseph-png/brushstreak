import Foundation

/// A civil calendar date (year, month, day) with no time and no time zone.
///
/// Completions are filed under the date the user was living in when they did the task.
/// Because no instant is stored in the key, later time zone or DST changes can never
/// move an existing completion to a different day.
struct DayKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    /// Date arithmetic is done in UTC, where every day is exactly 24 hours long.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private init(uncheckedYear year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Fails for dates that do not exist, such as 30 February.
    init?(year: Int, month: Int, day: Int) {
        let parts = DateComponents(year: year, month: month, day: day)
        guard let date = DayKey.utc.date(from: parts) else { return nil }
        let check = DayKey.utc.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        self.init(uncheckedYear: year, month: month, day: day)
    }

    /// Parses "2026-12-23".
    init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let y = parts[0], let m = parts[1], let d = parts[2] else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// The civil date shown on a clock in `timeZone` at `date`.
    init(civilDateOf date: Date, in timeZone: TimeZone) {
        var calendar = DayKey.utc
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(uncheckedYear: c.year!, month: c.month!, day: c.day!)
    }

    var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    private var utcMidnight: Date {
        DayKey.utc.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func adding(days: Int) -> DayKey {
        let moved = utcMidnight.addingTimeInterval(Double(days) * 86_400)
        let c = DayKey.utc.dateComponents([.year, .month, .day], from: moved)
        return DayKey(uncheckedYear: c.year!, month: c.month!, day: c.day!)
    }

    func days(until other: DayKey) -> Int {
        Int((other.utcMidnight.timeIntervalSince(utcMidnight) / 86_400).rounded())
    }

    /// 1 = Sunday … 7 = Saturday, matching `DateComponents.weekday`.
    var weekday: Int { DayKey.utc.component(.weekday, from: utcMidnight) }

    var isWeekend: Bool { weekday == 1 || weekday == 7 }

    var firstOfMonth: DayKey { DayKey(uncheckedYear: year, month: month, day: 1) }

    var daysInMonth: Int { DayKey.utc.range(of: .day, in: .month, for: utcMidnight)!.count }

    func addingMonths(_ months: Int) -> DayKey {
        let index = year * 12 + (month - 1) + months
        return DayKey(uncheckedYear: index / 12, month: index % 12 + 1, day: 1)
    }

    static func < (a: DayKey, b: DayKey) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    /// Localized text, for example "Wednesday, December 23".
    func formatted(_ template: String, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = DayKey.utc
        formatter.timeZone = DayKey.utc.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: utcMidnight)
    }

    // Stored as a string so saved data stays readable.
    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let key = DayKey(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad day \(text)"))
        }
        self = key
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Converts between instants and "brushing days".
///
/// A brushing day is named after the date you wake up on. It starts in the middle of your
/// usual sleep, so brushing at 2:30 AM still belongs to the evening before.
struct DayClock: Sendable {
    var timeZone: TimeZone
    /// Minutes from midnight of the named date. Negative when the day starts the evening before.
    var startOffset: Int
    /// Days that began earlier than usual, because the user woke up early.
    var earlyStarts: [DayKey: Date]

    init(timeZone: TimeZone, startOffset: Int = 0, earlyStarts: [DayKey: Date] = [:]) {
        self.timeZone = timeZone
        self.startOffset = min(max(startOffset, -719), 1439)
        self.earlyStarts = earlyStarts
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    func day(containing date: Date) -> DayKey {
        let civil = DayKey(civilDateOf: date, in: timeZone)
        // Compare against start instants rather than wall-clock times, so a DST change that
        // repeats or skips an hour cannot send us back to an earlier day.
        for offset in [1, 0, -1] {
            let day = civil.adding(days: offset)
            if date >= start(of: day) { return day }
        }
        return civil.adding(days: -2)
    }

    /// First instant of the brushing day.
    func start(of day: DayKey) -> Date {
        let usual = usualStart(of: day)
        if let early = earlyStarts[day], early < usual, early > usualStart(of: day.adding(days: -1)) { return early }
        return usual
    }

    func usualStart(of day: DayKey) -> Date { instant(on: day, minutes: startOffset) }

    func end(of day: DayKey) -> Date { start(of: day.adding(days: 1)) }

    /// A wall-clock time given in minutes from midnight of `day`. Values below 0 or above
    /// 1439 fall on the day before or after.
    func instant(on day: DayKey, minutes: Int) -> Date {
        let shift = Int((Double(minutes) / 1440).rounded(.down))
        let rest = minutes - shift * 1440
        return instant(civil: day.adding(days: shift), hour: rest / 60, minute: rest % 60)
    }

    /// The instant of a wall-clock time. Times skipped by DST move to the next valid time;
    /// times that occur twice use the first occurrence.
    func instant(civil: DayKey, hour: Int, minute: Int) -> Date {
        let calendar = self.calendar
        let parts = DateComponents(year: civil.year, month: civil.month, day: civil.day, hour: hour, minute: minute)
        // Search from well before the target; `nextDate` applies the DST policies explicitly.
        let noonBefore = calendar.date(from: DateComponents(
            year: civil.year, month: civil.month, day: civil.day, hour: 12))!.addingTimeInterval(-86_400)
        return calendar.nextDate(after: noonBefore, matching: parts,
                                 matchingPolicy: .nextTime, repeatedTimePolicy: .first)
            ?? calendar.date(from: parts)!
    }

    /// Hour and minute shown on a clock.
    func wallClock(_ date: Date) -> (civil: DayKey, hour: Int, minute: Int) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (DayKey(civilDateOf: date, in: timeZone), c.hour!, c.minute!)
    }

    /// Minutes from midnight of `day`, as a clock on the wall would show them.
    func minutes(of date: Date, on day: DayKey) -> Int {
        let wall = wallClock(date)
        return day.days(until: wall.civil) * 1440 + wall.hour * 60 + wall.minute
    }
}
