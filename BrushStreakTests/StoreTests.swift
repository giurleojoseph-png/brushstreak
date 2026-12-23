import XCTest
@testable import BrushStreak

/// Runs only in Xcode, because it needs SwiftData and the app itself.
@MainActor
final class StoreTests: XCTestCase {
    private func makeModel(_ store: CompletionStore? = nil) throws -> AppModel {
        let name = "BrushStreakTests"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        // Hours chosen around the current time, so that "now" is 30 minutes after waking up.
        let clock = DayClock(timeZone: .current), now = Date()
        let minute = clock.minutes(of: now, on: DayKey(civilDateOf: now, in: .current))
        let wake = (minute - 30 + 1440) % 1440
        let schedule = SleepSchedule(wakeWeekday: wake, wakeWeekend: wake, bedtime: (wake - 480 + 1440) % 1440)
        defaults.set(try JSONEncoder().encode(schedule), forKey: "schedule.v1")
        return AppModel(store: try store ?? CompletionStore(inMemory: true), defaults: defaults, isLive: false)
    }

    func testSaveIsIdempotentAndReversible() throws {
        let store = try CompletionStore(inMemory: true)
        let day = DayKey("2026-12-23")!
        for _ in 0..<2 {
            try store.set(DentalTask.allCases, on: day, .onTime, doneAt: Date(), timeZone: .current)
        }
        XCTAssertTrue(try store.loadLog().isPerfect(day))
        try store.set([.nightFloss], on: day, nil, doneAt: Date(), timeZone: .current)
        try store.set([.nightBrush], on: day, .late, doneAt: Date(), timeZone: .current)
        let log = try store.loadLog()
        XCTAssertFalse(log.isDone(.nightFloss, on: day))
        XCTAssertEqual(log.mark(.nightBrush, on: day), .late)
        XCTAssertEqual(log.doneCount(on: day), 3)
    }

    func testFactsSurviveAReload() throws {
        let store = try CompletionStore(inMemory: true)
        let day = DayKey("2026-12-23")!
        let facts = DayFacts(wake: Date(timeIntervalSince1970: 1_800_000_000), wakeSource: .health, nightOpenedAt: nil)
        try store.save(facts, on: day)
        try store.save(facts, on: day)
        XCTAssertEqual(try store.loadFacts(), [day.description: facts])
    }

    func testTapsFollowTheWindows() throws {
        let model = try makeModel()
        XCTAssertNil(model.tap(.morningBrush))
        XCTAssertEqual(model.engine.log.mark(.morningBrush, on: model.today), .onTime)
        XCTAssertNil(model.tap(.morningBrush)) // tapping again clears it
        XCTAssertNil(model.engine.log.mark(.morningBrush, on: model.today))
        guard case .tooEarly = model.tap(.nightBrush) else { return XCTFail("the night window is not open yet") }
        XCTAssertNil(model.engine.log.mark(.nightBrush, on: model.today))
        model.goingToBedEarly()
        XCTAssertNil(model.tap(.nightBrush))
        XCTAssertEqual(model.engine.log.mark(.nightBrush, on: model.today), .onTime)
    }

    func testLateMarkIsCorrectedByALaterWakeUp() throws {
        let model = try makeModel()
        let wake = model.engine.wake(on: model.today, model.clock)
        // Slept in: brushing six hours after the usual hour is late, until the real wake-up arrives.
        model.mark([.morningBrush], on: model.today, .late, doneAt: wake.addingTimeInterval(6 * 3600))
        XCTAssertEqual(model.engine.log.mark(.morningBrush, on: model.today), .late)
        model.correctWake(wake.addingTimeInterval(2 * 3600))
        XCTAssertEqual(model.engine.log.mark(.morningBrush, on: model.today), .onTime)
    }

    func testSleepDataSetsTheWakeUpTime() throws {
        let model = try makeModel()
        let end = Date().addingTimeInterval(-12 * 60)
        model.apply([SleepSample(start: end.addingTimeInterval(-7 * 3600), end: end, kind: .asleep)])
        XCTAssertEqual(model.engine.facts(on: model.today).wakeSource, .health)
        XCTAssertEqual(model.engine.wake(on: model.today, model.clock), end)
    }

    func testNotificationActionLogsTheReminderDay() async throws {
        let model = try makeModel()
        await model.handleNotification(action: NotificationService.Action.both, routine: .morning, day: model.today, deliveredAt: Date())
        XCTAssertTrue(model.engine.log.isOnTime(.morning, on: model.today))
        await model.handleNotification(action: NotificationService.Action.both, routine: .night, day: model.today.adding(days: -1), deliveredAt: Date())
        XCTAssertEqual(model.engine.log.doneCount(on: model.today.adding(days: -1)), 0)
    }
}
