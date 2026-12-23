import Foundation
import XCTest
#if canImport(BrushStreakCore)
@testable import BrushStreakCore
#else
@testable import BrushStreak
#endif

final class WindowTests: XCTestCase {
    private let wed = key("2026-12-23")

    func testWindowsFromUsualHours() {
        let e = engine(), c = e.clock(newYork)
        let morning = e.window(.morning, on: wed, c)
        XCTAssertEqual(morning.opens, at("2026-12-23 08:00"))
        XCTAssertEqual(morning.closes, at("2026-12-23 13:00"))
        let night = e.window(.night, on: wed, c)
        XCTAssertEqual(night.opens, at("2026-12-23 21:00"))
        XCTAssertEqual(night.closes, at("2026-12-24 02:00")) // after midnight, still Wednesday
        XCTAssertEqual(e.window(.morning, on: key("2026-12-26"), c).opens, at("2026-12-26 10:00"))
    }

    func testBedtimeBeforeMidnight() {
        let e = engine(SleepSchedule(wakeWeekday: 420, wakeWeekend: 420, bedtime: 1380))
        let night = e.window(.night, on: wed, e.clock(newYork))
        XCTAssertEqual(night.opens, at("2026-12-23 18:00"))
        XCTAssertEqual(night.closes, at("2026-12-23 23:00"))
    }

    func testRealWakeUpMovesTheMorningWindowOnly() {
        var e = engine()
        XCTAssertTrue(e.setWake(at("2026-12-23 10:24"), source: .health, on: wed))
        let c = e.clock(newYork)
        XCTAssertEqual(e.window(.morning, on: wed, c).closes, at("2026-12-23 15:24"))
        XCTAssertEqual(e.window(.night, on: wed, c).closes, at("2026-12-24 02:00"))
        XCTAssertEqual(e.window(.morning, on: key("2026-12-24"), c).closes, at("2026-12-24 13:00"))
    }

    func testMoreTrustworthyWakeUpWins() {
        var e = engine()
        XCTAssertTrue(e.setWake(at("2026-12-23 09:00"), source: .tapped, on: wed))
        XCTAssertTrue(e.setWake(at("2026-12-23 08:40"), source: .health, on: wed))
        XCTAssertTrue(e.setWake(at("2026-12-23 08:55"), source: .health, on: wed)) // slept a little longer
        XCTAssertFalse(e.setWake(at("2026-12-23 09:30"), source: .tapped, on: wed))
        XCTAssertTrue(e.setWake(at("2026-12-23 08:30"), source: .edited, on: wed))
        XCTAssertFalse(e.setWake(at("2026-12-23 08:55"), source: .health, on: wed))
        XCTAssertEqual(e.facts(on: wed).wake, at("2026-12-23 08:30"))
    }

    func testStatesThroughOneDay() {
        var e = engine()
        let c = e.clock(newYork)
        func m(_ t: String) -> RoutineState { e.state(of: .morning, on: wed, at: at(t), c) }
        func n(_ t: String) -> RoutineState { e.state(of: .night, on: wed, at: at(t), c) }
        XCTAssertEqual(m("2026-12-23 07:00"), .asleep(until: at("2026-12-23 08:00")))
        XCTAssertEqual(m("2026-12-23 08:00"), .open(closes: at("2026-12-23 13:00")))
        XCTAssertEqual(m("2026-12-23 13:00"), .open(closes: at("2026-12-23 13:00")))
        XCTAssertEqual(m("2026-12-23 13:01"), .missed(closed: at("2026-12-23 13:00")))
        XCTAssertEqual(n("2026-12-23 20:59"), .upcoming(opens: at("2026-12-23 21:00")))
        XCTAssertEqual(n("2026-12-24 01:59"), .open(closes: at("2026-12-24 02:00")))
        XCTAssertEqual(n("2026-12-24 02:01"), .missed(closed: at("2026-12-24 02:00")))
        XCTAssertEqual(e.focus(on: wed, at: at("2026-12-23 09:00"), c), .morning)
        for t in Routine.morning.tasks { e.log.set(t, on: wed, .onTime) }
        XCTAssertEqual(m("2026-12-23 23:00"), .done(onTime: true))
        XCTAssertEqual(e.focus(on: wed, at: at("2026-12-23 09:00"), c), .night)
    }

    func testAcceptsAndEarlyNight() {
        var e = engine()
        var c = e.clock(newYork)
        XCTAssertTrue(e.window(.morning, on: wed, c).accepts(at("2026-12-23 07:10"))) // up before the usual hour
        XCTAssertFalse(e.window(.morning, on: wed, c).accepts(at("2026-12-23 13:01")))
        XCTAssertFalse(e.window(.night, on: wed, c).accepts(at("2026-12-23 19:00")))
        e.facts[wed.description] = DayFacts(nightOpenedAt: at("2026-12-23 19:00"))
        c = e.clock(newYork)
        XCTAssertTrue(e.window(.night, on: wed, c).accepts(at("2026-12-23 19:00")))
        XCTAssertTrue(e.window(.night, on: wed, c).accepts(at("2026-12-24 01:30")))
    }

    func testMissingAWindowEndsTheStreakTheSameDay() {
        var e = engine(testHours, perfectLog(["2026-12-20", "2026-12-21", "2026-12-22"]))
        XCTAssertEqual(e.streak(at: at("2026-12-23 12:59"), newYork).current, 3)
        XCTAssertEqual(e.streak(at: at("2026-12-23 13:01"), newYork).current, 0)
        XCTAssertEqual(e.streak(at: at("2026-12-23 13:01"), newYork).longest, 3)
        // Sleep data arrives late and shows a later wake-up: the streak comes back.
        e.setWake(at("2026-12-23 10:30"), source: .health, on: wed)
        XCTAssertEqual(e.streak(at: at("2026-12-23 13:01"), newYork).current, 3)
        // Brushing late does not save it.
        e.log.set(.morningBrush, on: wed, .late)
        XCTAssertEqual(e.streak(at: at("2026-12-23 13:01"), newYork).current, 0)
    }

    func testStreakSurvivesTheNightWindowAcrossMidnight() {
        var e = engine(testHours, perfectLog(["2026-12-22"]))
        for t in Routine.morning.tasks { e.log.set(t, on: wed, .onTime) }
        XCTAssertEqual(e.streak(at: at("2026-12-24 01:30"), newYork).current, 1)
        for t in Routine.night.tasks { e.log.set(t, on: wed, .onTime) }
        XCTAssertEqual(e.streak(at: at("2026-12-24 01:31"), newYork).current, 2)
        XCTAssertEqual(e.streak(at: at("2026-12-24 05:01"), newYork).current, 2)
    }

    func testMarksOnlyEverImprove() {
        let late = BrushWindow(routine: .morning, opens: at("2026-12-23 08:00"), closes: at("2026-12-23 13:00"))
        let moved = BrushWindow(routine: .morning, opens: at("2026-12-23 10:00"), closes: at("2026-12-23 15:00"))
        XCTAssertEqual(BrushEngine.upgraded(.late, doneAt: at("2026-12-23 14:00"), window: late), .late)
        XCTAssertEqual(BrushEngine.upgraded(.late, doneAt: at("2026-12-23 14:00"), window: moved), .onTime)
        XCTAssertEqual(BrushEngine.upgraded(.onTime, doneAt: at("2026-12-23 14:00"), window: late), .onTime)
    }

    func testScheduleSanity() {
        XCTAssertTrue(testHours.isUsable)
        XCTAssertTrue(SleepSchedule.standard.isUsable)
        XCTAssertFalse(SleepSchedule(wakeWeekday: 420, wakeWeekend: 420, bedtime: 420).isUsable)
        XCTAssertFalse(SleepSchedule(wakeWeekday: 420, wakeWeekend: 420, bedtime: 360).isUsable)
    }

    func testEveryMinuteOfAYearHasOneConsistentAnswer() {
        // Any usable schedule: windows sit inside their own day and the night follows the morning.
        for schedule in [testHours, .standard, SleepSchedule(wakeWeekday: 960, wakeWeekend: 900, bedtime: 480),
                         SleepSchedule(wakeWeekday: 390, wakeWeekend: 480, bedtime: 1350)] {
            let e = engine(schedule), c = e.clock(newYork)
            var day = key("2026-01-01")
            while day < key("2027-01-01") {
                let m = e.window(.morning, on: day, c), n = e.window(.night, on: day, c)
                XCTAssertGreaterThanOrEqual(m.opens, c.start(of: day))
                XCTAssertLessThanOrEqual(n.closes, c.end(of: day))
                XCTAssertLessThan(m.opens, n.closes)
                XCTAssertEqual(m.closes.timeIntervalSince(m.opens), 5 * 3600)
                XCTAssertEqual(n.closes.timeIntervalSince(n.opens), 5 * 3600)
                day = day.adding(days: 1)
            }
        }
    }
}
