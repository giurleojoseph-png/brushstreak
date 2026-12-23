import Foundation
import XCTest
#if canImport(BrushStreakCore)
@testable import BrushStreakCore
#else
@testable import BrushStreak
#endif

final class StreakTests: XCTestCase {
    func testEmpty() {
        let s = StreakSummary(log: CompletionLog(), today: key("2026-12-23"))
        XCTAssertEqual([s.current, s.longest, s.perfectDays], [0, 0, 0])
        XCTAssertFalse(s.needsToday)
    }

    func testPerfectDayNeedsAllFourOnTime() {
        var log = CompletionLog()
        let d = key("2026-12-23")
        for t in [DentalTask.morningBrush, .morningFloss, .nightBrush] { log.set(t, on: d, .onTime) }
        XCTAssertFalse(log.isPerfect(d))
        log.set(.nightFloss, on: d, .late)
        XCTAssertFalse(log.isPerfect(d))
        XCTAssertEqual(StreakSummary(log: log, today: d).current, 0)
        log.set(.nightFloss, on: d, .onTime)
        XCTAssertTrue(log.isPerfect(d))
        XCTAssertEqual(StreakSummary(log: log, today: d).current, 1)
        log.set(.morningFloss, on: d, nil)
        XCTAssertFalse(log.isPerfect(d))
        XCTAssertEqual(log.doneCount(on: d), 3)
    }

    func testUnfinishedTodayKeepsStreakButMissedDayEndsIt() {
        let log = perfectLog(["2026-12-20", "2026-12-21", "2026-12-22"])
        let today = StreakSummary(log: log, today: key("2026-12-23"))
        XCTAssertEqual(today.current, 3)
        XCTAssertTrue(today.needsToday)
        XCTAssertEqual(StreakSummary(log: log, today: key("2026-12-23"), todayFailed: true).current, 0)
        let afterMiss = StreakSummary(log: log, today: key("2026-12-24"))
        XCTAssertEqual(afterMiss.current, 0)
        XCTAssertEqual(afterMiss.longest, 3)
    }

    func testPartialDayBreaksStreakAndCorrectionRepairsIt() {
        var log = perfectLog(["2026-12-20", "2026-12-22"])
        log.set(.morningBrush, on: key("2026-12-21"), .onTime)
        XCTAssertEqual(StreakSummary(log: log, today: key("2026-12-22")).current, 1)
        for t in DentalTask.allCases { log.set(t, on: key("2026-12-21"), .onTime) }
        XCTAssertEqual(StreakSummary(log: log, today: key("2026-12-22")).current, 3)
    }

    func testStreakAcrossYearLeapDayAndDST() {
        var days: [String] = []
        var d = key("2027-12-01")
        while d <= key("2028-11-30") { days.append(d.description); d = d.adding(days: 1) }
        let s = StreakSummary(log: perfectLog(days), today: key("2028-11-30"))
        XCTAssertEqual(s.current, 366)
        XCTAssertEqual(s.longest, 366)
    }

    func testDateLineWestwardRepeatsADay() {
        // Finished the 24th in Auckland, landed in Honolulu where it is still the 23rd.
        let log = perfectLog(["2026-12-22", "2026-12-23", "2026-12-24"])
        XCTAssertEqual(StreakSummary(log: log, today: key("2026-12-23")).current, 3)
    }

    func testStatuses() {
        var log = perfectLog(["2026-12-20"])
        log.set(.nightBrush, on: key("2026-12-22"), .onTime)
        let status = { (d: String) in DayStatus(day: key(d), today: key("2026-12-23"), log: log, firstDay: key("2026-12-20")) }
        XCTAssertEqual(status("2026-12-19"), .untracked)
        XCTAssertEqual(status("2026-12-20"), .perfect)
        XCTAssertEqual(status("2026-12-21"), .missed)
        XCTAssertEqual(status("2026-12-22"), .partial(1))
        XCTAssertEqual(status("2026-12-23"), .inProgress(0))
        XCTAssertEqual(status("2026-12-24"), .future)
    }

    func testWidgetRollsOverWithoutTheApp() throws {
        var e = engine(testHours, perfectLog(["2026-12-22", "2026-12-23"]))
        e.setWake(at("2026-12-23 08:20"), source: .health, on: key("2026-12-23"))
        let copy = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(WidgetSnapshot(engine: e)))
        XCTAssertEqual(copy.engine, e)
        let dates = WidgetState.refreshDates(engine: copy.engine, from: at("2026-12-23 22:00"), timeZone: newYork)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertTrue(dates.contains(at("2026-12-24 05:00")))
        XCTAssertTrue(dates.contains(at("2026-12-24 08:00")))
        let now = WidgetState(engine: copy.engine, at: dates[0], timeZone: newYork)
        XCTAssertTrue(now.isPerfect)
        XCTAssertEqual(now.streak.current, 2)
        let morning = WidgetState(engine: copy.engine, at: at("2026-12-24 08:00"), timeZone: newYork)
        XCTAssertEqual(morning.states[.morning], .open(closes: at("2026-12-24 13:00")))
        XCTAssertEqual(morning.focus, .morning)
        XCTAssertEqual(morning.streak.current, 2)
        let missed = WidgetState(engine: copy.engine, at: at("2026-12-24 13:01"), timeZone: newYork)
        XCTAssertEqual(missed.streak.current, 0)
        XCTAssertEqual(missed.focus, .night)
    }
}
