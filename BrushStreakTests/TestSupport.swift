import Foundation
import XCTest
#if canImport(BrushStreakCore)
@testable import BrushStreakCore
#else
@testable import BrushStreak
#endif

let newYork = TimeZone(identifier: "America/New_York")!
let usEnglish = Locale(identifier: "en_US")

/// Up at 8 on weekdays and 10 on weekends, asleep by 2 AM. Days turn over at 5 AM.
let testHours = SleepSchedule(wakeWeekday: 8 * 60, wakeWeekend: 10 * 60, bedtime: 2 * 60)

func key(_ s: String) -> DayKey { DayKey(s)! }

/// "2026-12-23 21:30" in a time zone.
func at(_ text: String, _ zone: TimeZone = newYork) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = zone
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: text)!
}

func perfectLog(_ days: [String]) -> CompletionLog {
    var log = CompletionLog()
    for d in days { for t in DentalTask.allCases { log.set(t, on: key(d), .onTime) } }
    return log
}

func engine(_ schedule: SleepSchedule = testHours, _ log: CompletionLog = .init()) -> BrushEngine {
    var e = BrushEngine(schedule: schedule)
    e.log = log
    return e
}

/// Imitates how iOS stores and delivers calendar-triggered local notifications.
final class FakeNotificationCenter {
    private(set) var pending: [String: PlannedNotification] = [:]
    struct Delivery: Equatable { var id: String; var routine: Routine; var date: Date; var day: DayKey?; var body: String }

    func apply(_ plan: [PlannedNotification], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set(plan.map(\.id)).count, plan.count, "duplicate ids", file: file, line: line)
        XCTAssertLessThanOrEqual(plan.count, ReminderPlanner.capacity, file: file, line: line)
        pending = Dictionary(plan.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Delivers whatever matches the wall clock at this minute.
    func deliver(at date: Date, zone: TimeZone) -> [Delivery] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.hour, .minute, .weekday], from: date)
        let civil = DayKey(civilDateOf: date, in: zone)
        var out: [Delivery] = []
        for (id, n) in pending {
            switch n.trigger {
            case let .weekly(w, h, m):
                if c.weekday == w, c.hour == h, c.minute == m { out.append(.init(id: id, routine: n.routine, date: date, day: n.day, body: n.body)) }
            case let .once(d, h, m):
                if civil == d, c.hour == h, c.minute == m {
                    out.append(.init(id: id, routine: n.routine, date: date, day: n.day, body: n.body))
                    pending[id] = nil
                }
            }
        }
        return out.sorted { $0.id < $1.id }
    }
}
