import Foundation
import XCTest
#if canImport(BrushStreakCore)
@testable import BrushStreakCore
#else
@testable import BrushStreak
#endif

final class DayTests: XCTestCase {
    func testKeyValidationAndArithmetic() {
        XCTAssertNil(DayKey("2026-02-30"))
        XCTAssertNil(DayKey("garbage"))
        XCTAssertNotNil(DayKey("2028-02-29"))
        XCTAssertEqual(key("2026-12-31").adding(days: 1), key("2027-01-01"))
        XCTAssertEqual(key("2028-02-28").adding(days: 1), key("2028-02-29"))
        XCTAssertEqual(key("2026-12-23").weekday, 4) // Wednesday
        XCTAssertTrue(key("2026-12-26").isWeekend)
        XCTAssertFalse(key("2026-12-25").isWeekend)
        XCTAssertEqual(key("2026-12-23").days(until: key("2027-01-02")), 10)
        XCTAssertEqual(key("2026-01-15").addingMonths(-1), key("2025-12-01"))
        XCTAssertEqual(key("2026-12-15").addingMonths(1), key("2027-01-01"))
        XCTAssertEqual(key("2028-02-10").daysInMonth, 29)
    }

    func testMidnightBoundary() {
        let clock = DayClock(timeZone: newYork)
        XCTAssertEqual(clock.day(containing: at("2026-12-23 23:59")), key("2026-12-23"))
        XCTAssertEqual(clock.day(containing: at("2026-12-24 00:00")), key("2026-12-24"))
    }

    func testDaysTurnOverInTheMiddleOfSleep() {
        XCTAssertEqual(testHours.dayStartOffset, 5 * 60)
        let clock = engine().clock(newYork)
        XCTAssertEqual(clock.day(containing: at("2026-12-24 04:59")), key("2026-12-23"))
        XCTAssertEqual(clock.day(containing: at("2026-12-24 05:00")), key("2026-12-24"))
        // Ordinary sleeper: 11 PM to 7 AM.
        XCTAssertEqual(SleepSchedule(wakeWeekday: 420, wakeWeekend: 420, bedtime: 1380).dayStartOffset, 180)
        // Very early riser: 7 PM to 3 AM. The day starts at 11 PM the evening before.
        let early = SleepSchedule(wakeWeekday: 180, wakeWeekend: 180, bedtime: 1140)
        XCTAssertEqual(early.dayStartOffset, -60)
        XCTAssertEqual(engine(early).clock(newYork).day(containing: at("2026-12-23 23:30")), key("2026-12-24"))
        // Night worker: 8 AM to 4 PM.
        let worker = SleepSchedule(wakeWeekday: 960, wakeWeekend: 960, bedtime: 480)
        XCTAssertEqual(worker.dayStartOffset, 720)
        XCTAssertEqual(engine(worker).clock(newYork).day(containing: at("2026-12-24 07:00")), key("2026-12-23"))
    }

    func testEveryDayIsContiguousThroughDaylightSaving() {
        for zone in ["America/New_York", "Europe/London", "Australia/Lord_Howe", "America/Santiago", "Africa/Cairo", "Asia/Kolkata"] {
            for offset in [-300, -60, 0, 90, 120, 180, 300, 360, 720, 1020] {
                let clock = DayClock(timeZone: TimeZone(identifier: zone)!, startOffset: offset)
                var day = key("2026-01-01")
                while day < key("2027-01-02") {
                    let start = clock.start(of: day)
                    XCTAssertEqual(clock.day(containing: start), day, "\(zone) \(offset)")
                    XCTAssertEqual(clock.day(containing: start.addingTimeInterval(-1)), day.adding(days: -1), "\(zone) \(offset)")
                    let hours = clock.end(of: day).timeIntervalSince(start) / 3600
                    XCTAssertTrue((23...25).contains(hours), "\(zone) \(day) \(hours)")
                    day = day.adding(days: 1)
                }
            }
        }
    }

    func testDayNeverGoesBackwardsWithinAZone() {
        let clock = DayClock(timeZone: newYork, startOffset: 60) // clocks repeat 1 AM on Nov 1, 2026
        var last = key("2026-10-31")
        for minute in 0..<(48 * 60) {
            let d = clock.day(containing: at("2026-10-31 12:00").addingTimeInterval(Double(minute) * 60))
            XCTAssertGreaterThanOrEqual(d, last)
            last = d
        }
    }

    func testWakingUpEarlyStartsTheDayEarly() {
        var e = engine()
        e.setWake(at("2026-12-24 04:10"), source: .health, on: key("2026-12-24"))
        let clock = e.clock(newYork)
        XCTAssertEqual(clock.day(containing: at("2026-12-24 04:09")), key("2026-12-23"))
        XCTAssertEqual(clock.day(containing: at("2026-12-24 04:10")), key("2026-12-24"))
        XCTAssertEqual(clock.day(containing: at("2026-12-25 04:10")), key("2026-12-24"))
    }

    func testHistoryDoesNotMoveWithTimeZone() {
        // 11 PM in New York is already the next day in London, but the record stays put.
        let moment = at("2026-12-23 23:00")
        let recorded = DayClock(timeZone: newYork).day(containing: moment)
        var log = CompletionLog()
        log.set(.nightBrush, on: recorded, .onTime)
        XCTAssertEqual(DayClock(timeZone: TimeZone(identifier: "Europe/London")!).day(containing: moment), key("2026-12-24"))
        XCTAssertTrue(log.isDone(.nightBrush, on: key("2026-12-23")))
    }

    func testTimer() {
        var t = BrushTimer()
        let s = at("2026-12-23 08:00")
        t.start(at: s)
        XCTAssertEqual(t.remaining(at: s), 120)
        XCTAssertEqual(t.section(at: s.addingTimeInterval(29.9)), 0)
        XCTAssertEqual(t.section(at: s.addingTimeInterval(30)), 1)
        t.pause(at: s.addingTimeInterval(50))
        XCTAssertEqual(t.remaining(at: s.addingTimeInterval(500)), 70)
        XCTAssertFalse(t.tick(at: s.addingTimeInterval(500)))
        t.start(at: s.addingTimeInterval(1000))
        XCTAssertFalse(t.tick(at: s.addingTimeInterval(1069)))
        XCTAssertTrue(t.tick(at: s.addingTimeInterval(5000))) // returned from background late
        XCTAssertFalse(t.tick(at: s.addingTimeInterval(5001)))
        XCTAssertEqual(t.phase, .finished)
    }
}
