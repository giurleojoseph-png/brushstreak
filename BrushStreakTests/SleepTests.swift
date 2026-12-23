import Foundation
import XCTest
#if canImport(BrushStreakCore)
@testable import BrushStreakCore
#else
@testable import BrushStreak
#endif

final class SleepTests: XCTestCase {
    private func asleep(_ a: String, _ b: String) -> SleepSample { SleepSample(start: at(a), end: at(b), kind: .asleep) }
    private func inBed(_ a: String, _ b: String) -> SleepSample { SleepSample(start: at(a), end: at(b), kind: .inBed) }

    private func wakes(_ samples: [SleepSample], _ schedule: SleepSchedule = testHours) -> [DayKey: SleepSession] {
        SleepAnalyzer.mainSleeps(SleepAnalyzer.sessions(from: samples), schedule: schedule, timeZone: newYork)
    }

    func testStagesAreJoinedIntoOneNight() {
        let night = [asleep("2026-12-23 01:50", "2026-12-23 04:00"), asleep("2026-12-23 04:10", "2026-12-23 07:00"),
                     asleep("2026-12-23 07:40", "2026-12-23 09:05")]
        let sessions = SleepAnalyzer.sessions(from: night.shuffled())
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].start, at("2026-12-23 01:50"))
        XCTAssertEqual(sessions[0].end, at("2026-12-23 09:05"))
        XCTAssertEqual(wakes(night)[key("2026-12-23")]?.end, at("2026-12-23 09:05"))
    }

    func testNapsAreIgnored() {
        let day = [asleep("2026-12-23 02:00", "2026-12-23 09:00"), asleep("2026-12-23 15:00", "2026-12-23 16:30")]
        XCTAssertEqual(wakes(day)[key("2026-12-23")]?.end, at("2026-12-23 09:00"))
        XCTAssertNil(wakes([day[1]])[key("2026-12-23")])
    }

    func testTwoDevicesReportingTheSameNight() {
        let sessions = SleepAnalyzer.sessions(from: [
            asleep("2026-12-23 02:00", "2026-12-23 09:00"), asleep("2026-12-23 02:10", "2026-12-23 08:50"),
            inBed("2026-12-23 01:00", "2026-12-23 09:45")])
        XCTAssertEqual(sessions, [SleepSession(start: at("2026-12-23 02:00"), end: at("2026-12-23 09:00"), asleep: 7 * 3600)])
    }

    func testInBedIsTheFallback() {
        XCTAssertEqual(wakes([inBed("2026-12-23 02:00", "2026-12-23 08:30")])[key("2026-12-23")]?.end, at("2026-12-23 08:30"))
    }

    func testEarlyAlarmCountsForTheNewDay() {
        let w = wakes([asleep("2026-12-23 01:00", "2026-12-23 04:20")])
        XCTAssertEqual(w[key("2026-12-23")]?.end, at("2026-12-23 04:20"))
        XCTAssertNil(w[key("2026-12-22")])
    }

    func testSleepingInUntilTheAfternoon() {
        XCTAssertEqual(wakes([asleep("2026-12-26 06:30", "2026-12-26 14:15")])[key("2026-12-26")]?.end, at("2026-12-26 14:15"))
    }

    func testEmptyAndBrokenSamples() {
        XCTAssertTrue(SleepAnalyzer.sessions(from: []).isEmpty)
        XCTAssertTrue(SleepAnalyzer.sessions(from: [asleep("2026-12-23 09:00", "2026-12-23 09:00"), asleep("2026-12-23 09:00", "2026-12-23 08:00")]).isEmpty)
    }

    private func nights(_ list: [(String, String, String)]) -> [DayKey: SleepSession] {
        // (wake date, asleep time, wake time); asleep after noon means the evening before.
        var result: [DayKey: SleepSession] = [:]
        for (date, bed, wake) in list {
            let day = key(date)
            let bedDay = bed > "12:00" ? day.adding(days: -1) : day
            let start = at("\(bedDay) \(bed)"), end = at("\(date) \(wake)")
            result[day] = SleepSession(start: start, end: end, asleep: end.timeIntervalSince(start))
        }
        return result
    }

    func testLearnsWeekdaysWeekendsAndLateBedtime() {
        let s = SleepAnalyzer.learnedSchedule(from: nights([
            ("2026-12-14", "00:10", "07:00"), ("2026-12-15", "00:40", "07:10"), ("2026-12-16", "01:30", "06:50"),
            ("2026-12-17", "00:20", "07:05"), ("2026-12-18", "01:00", "07:00"),
            ("2026-12-19", "01:30", "08:30"), ("2026-12-20", "01:20", "08:50")]), current: testHours, timeZone: newYork)
        XCTAssertEqual(s.wakeWeekday, 7 * 60)
        XCTAssertEqual(s.wakeWeekend, 8 * 60 + 40)
        XCTAssertEqual(s.bedtime, 90)
        XCTAssertTrue(s.isUsable)
    }

    func testBedtimesOnBothSidesOfMidnight() {
        let s = SleepAnalyzer.learnedSchedule(from: nights([
            ("2026-12-14", "23:20", "07:00"), ("2026-12-15", "23:40", "07:00"), ("2026-12-16", "00:10", "07:00"),
            ("2026-12-17", "23:30", "07:00"), ("2026-12-18", "23:50", "07:00")]), current: .standard, timeZone: newYork)
        XCTAssertTrue(s.bedtime >= 1430 || s.bedtime <= 10, "\(s.bedtime)")
        XCTAssertEqual(s.wakeWeekend, SleepSchedule.standard.wakeWeekend) // no weekend nights yet
    }

    func testTooFewNightsChangeNothing() {
        XCTAssertEqual(SleepAnalyzer.learnedSchedule(from: nights([("2026-12-14", "01:10", "12:00")]), current: testHours, timeZone: newYork), testHours)
    }
}
