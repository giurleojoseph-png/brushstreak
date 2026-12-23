import Foundation
import XCTest
#if canImport(BrushStreakCore)
@testable import BrushStreakCore
#else
@testable import BrushStreak
#endif

final class ReminderTests: XCTestCase {
    private let wed = key("2026-12-23")

    private func plan(_ now: String, _ e: BrushEngine = engine(), _ s: ReminderSettings = .init(), sent: DayKey? = nil) -> ReminderPlan {
        ReminderPlanner.plan(now: at(now), timeZone: newYork, engine: e, settings: s, wakeAlertSentFor: sent, locale: usEnglish)
    }

    private func once(_ p: ReminderPlan, _ id: String) -> PlannedNotification.Trigger? {
        p.notifications.first { $0.id == id }?.trigger
    }

    func testDefaultPlanHasForeverRemindersPlusFollowUps() {
        let p = plan("2026-12-23 03:34").notifications
        let weekly = p.filter { if case .weekly = $0.trigger { return true } else { return false } }
        XCTAssertEqual(weekly.count, 14)
        XCTAssertEqual(p.count, ReminderPlanner.capacity)
        XCTAssertEqual(once(.init(notifications: p), "reminder.main.morning.w4"), .weekly(weekday: 4, hour: 8, minute: 10))
        XCTAssertEqual(once(.init(notifications: p), "reminder.main.morning.w7"), .weekly(weekday: 7, hour: 10, minute: 10))
        XCTAssertEqual(once(.init(notifications: p), "reminder.main.night.w4"), .weekly(weekday: 4, hour: 22, minute: 0))
    }

    func testTimesAndTextOfOneDay() {
        let p = plan("2026-12-23 05:30")
        XCTAssertEqual(once(p, "reminder.follow.morning.2026-12-23.1"), .once(civil: wed, hour: 9, minute: 10))
        XCTAssertEqual(once(p, "reminder.last.morning.2026-12-23"), .once(civil: wed, hour: 12, minute: 15))
        XCTAssertEqual(once(p, "reminder.last.night.2026-12-23"), .once(civil: key("2026-12-24"), hour: 1, minute: 15))
        let last = p.notifications.first { $0.id == "reminder.last.morning.2026-12-23" }
        XCTAssertEqual(last?.title, "45 minutes left")
        XCTAssertEqual(last?.body.replacingOccurrences(of: "\u{202F}", with: " "),
                       "Still to do: brush and floss. The morning window closes at 1:00 PM.")
    }

    func testNeverOverCapacityForAnySettings() {
        var e = engine()
        e.log.set(.morningBrush, on: wed, .onTime)
        e.log.set(.nightFloss, on: wed, .onTime)
        e.setWake(at("2026-12-23 06:40"), source: .health, on: wed)
        for count in 0...3 { for gap in [15, 30, 60, 120] { for lastCall in [true, false] { for bed in stride(from: 0, to: 1440, by: 60) {
            e.schedule.bedtime = bed
            guard e.schedule.isUsable else { continue }
            var s = ReminderSettings()
            s.followUpCount = count; s.followUpMinutes = gap; s.lastCall = lastCall
            let p = plan("2026-12-23 07:00", e, s).notifications
            XCTAssertLessThanOrEqual(p.count, ReminderPlanner.capacity)
            XCTAssertEqual(Set(p.map(\.id)).count, p.count)
        } } } }
    }

    func testAllOffMeansNothing() {
        var s = ReminderSettings()
        s.morningOn = false; s.nightOn = false
        var e = engine()
        e.setWake(at("2026-12-23 06:40"), source: .health, on: wed)
        XCTAssertEqual(plan("2026-12-23 07:00", e, s), ReminderPlan(notifications: [], wakeAlert: nil))
    }

    func testSleepingInMovesTheWholeMorning() {
        var e = engine()
        e.setWake(at("2026-12-23 10:30"), source: .health, on: wed)
        let p = plan("2026-12-23 10:55", e)
        // The usual 8:10 reminder came while asleep, so tell the user right now.
        XCTAssertEqual(p.wakeAlert?.day, wed)
        XCTAssertEqual(p.wakeAlert?.body.replacingOccurrences(of: "\u{202F}", with: " "),
                       "You woke at 10:30 AM. Still to do: brush and floss. Finish by 3:30 PM.")
        XCTAssertEqual(once(p, "reminder.follow.morning.2026-12-23.1"), .once(civil: wed, hour: 11, minute: 40))
        XCTAssertEqual(once(p, "reminder.last.morning.2026-12-23"), .once(civil: wed, hour: 14, minute: 45))
        XCTAssertNil(plan("2026-12-23 10:56", e, sent: wed).wakeAlert)
    }

    func testWakingEarlyReplacesTodaysUsualReminder() {
        var e = engine()
        e.setWake(at("2026-12-23 06:40"), source: .health, on: wed)
        var p = plan("2026-12-23 06:45", e)
        XCTAssertNil(p.wakeAlert) // the 6:50 reminder is still coming
        XCTAssertEqual(once(p, "reminder.main.morning.2026-12-23"), .once(civil: wed, hour: 6, minute: 50))
        XCTAssertNil(once(p, "reminder.main.morning.w4"))
        XCTAssertEqual(once(p, "reminder.main.morning.2026-12-30"), .once(civil: key("2026-12-30"), hour: 8, minute: 10))
        p = plan("2026-12-23 07:15", e)
        XCTAssertNotNil(p.wakeAlert)
        XCTAssertNil(once(p, "reminder.main.morning.w4")) // no second reminder at 8:10
    }

    func testNoWakeAlertWhenTheUsualReminderAlreadyDidTheJob() {
        var e = engine()
        e.setWake(at("2026-12-23 07:50"), source: .health, on: wed)
        XCTAssertNil(plan("2026-12-23 09:00", e).wakeAlert)
    }

    func testNoWakeAlertWhenDoneOrTooLate() {
        var e = engine()
        e.setWake(at("2026-12-23 10:30"), source: .health, on: wed)
        XCTAssertNil(plan("2026-12-23 15:20", e).wakeAlert)
        for t in Routine.morning.tasks { e.log.set(t, on: wed, .onTime) }
        XCTAssertNil(plan("2026-12-23 10:55", e).wakeAlert)
    }

    // MARK: Simulated phone

    private struct Result { var deliveries: [FakeNotificationCenter.Delivery]; var alerts: [Date]; var engine: BrushEngine }

    /// Runs the phone minute by minute. The plan refreshes only when the app gets to run:
    /// after an action on a notification, when the app is opened, or when sleep data arrives.
    private func simulate(from: String, minutes: Int, engine start: BrushEngine = engine(), settings: ReminderSettings = .init(),
                          act: (FakeNotificationCenter.Delivery) -> [DentalTask] = { _ in [] },
                          opens: [Date: [DentalTask]] = [:], sleep: [Date: (DayKey, Date)] = [:]) -> Result {
        let center = FakeNotificationCenter()
        var e = start
        var now = at(from)
        var alerts: [Date] = []
        var sent: DayKey?
        func refresh(_ time: Date) {
            let p = ReminderPlanner.plan(now: time, timeZone: newYork, engine: e, settings: settings, wakeAlertSentFor: sent, locale: usEnglish)
            center.apply(p.notifications)
            if let alert = p.wakeAlert { alerts.append(time); sent = alert.day }
        }
        func log(_ tasks: [DentalTask], _ time: Date) {
            let clock = e.clock(newYork), day = clock.day(containing: time)
            for t in tasks where !e.log.isDone(t, on: day) {
                e.log.set(t, on: day, e.window(t.routine, on: day, clock).accepts(time) ? .onTime : .late)
            }
            refresh(time)
        }
        refresh(now)
        var all: [FakeNotificationCenter.Delivery] = []
        for _ in 0..<minutes {
            now = now.addingTimeInterval(60)
            for d in center.deliver(at: now, zone: newYork) {
                all.append(d)
                let tasks = act(d)
                if !tasks.isEmpty { log(tasks, now.addingTimeInterval(20)) }
            }
            if let (day, wake) = sleep[now] { e.setWake(wake, source: .health, on: day); refresh(now) }
            if let tasks = opens[now] { log(tasks, now) }
        }
        return Result(deliveries: all, alerts: alerts, engine: e)
    }

    func testFirstRemindersFireEveryDayForAYearWithoutOpeningTheApp() {
        let all = simulate(from: "2026-12-23 03:34", minutes: 365 * 1440).deliveries
        let main = all.filter { $0.id.contains(".main.") }
        XCTAssertEqual(main.filter { $0.routine == .morning }.count, 365)
        XCTAssertEqual(main.filter { $0.routine == .night }.count, 365)
        // Follow-ups cover at least the first week even when nothing is ever opened.
        let clock = engine().clock(newYork)
        for offset in 0..<7 {
            let day = wed.adding(days: offset)
            XCTAssertEqual(all.filter { !$0.id.contains(".main.") && clock.day(containing: $0.date) == day }.count, 6, "\(day)")
        }
    }

    func testMarkingDoneFromNotificationStopsRemindersAndBuildsTheStreak() {
        let r = simulate(from: "2026-12-23 05:30", minutes: 60 * 1440, act: { $0.routine.tasks })
        XCTAssertEqual(r.deliveries.count, 120)
        XCTAssertTrue(r.deliveries.allSatisfy { $0.id.contains(".main.") })
        XCTAssertEqual(r.engine.streak(at: at("2027-02-20 12:00"), newYork).longest, 60)
    }

    func testPartialRoutineStillGetsRemindersNamingTheMissingTask() {
        let all = simulate(from: "2026-12-23 05:30", minutes: 900, act: { $0.id.contains("main.morning") ? [.morningBrush] : [] }).deliveries
        let f = all.filter { $0.id.contains("follow.morning") || $0.id.contains("last.morning") }
        XCTAssertEqual(f.count, 3)
        XCTAssertTrue(f.allSatisfy { $0.body.hasPrefix("Still to do: floss.") })
    }

    func testFinishingEarlySilencesTodayButNotLaterDays() {
        let r = simulate(from: "2026-12-23 05:30", minutes: 35 * 1440, opens: [at("2026-12-23 07:00"): Routine.morning.tasks])
        let clock = engine().clock(newYork)
        let mornings = r.deliveries.filter { $0.id.contains("main.morning") }.map { clock.day(containing: $0.date) }
        XCTAssertEqual(mornings, (1...34).map { wed.adding(days: $0) })
        XCTAssertFalse(mornings.contains(wed))
        XCTAssertFalse(r.deliveries.contains { $0.id.contains("morning.2026-12-23") })
    }

    func testRandomLifeNeverNagsWronglyAndNeverForgets() {
        var rng = SystemRandomNumberGenerator()
        for round in 0..<30 {
            let schedule = [testHours, SleepSchedule(wakeWeekday: 420, wakeWeekend: 540, bedtime: 1380),
                            SleepSchedule(wakeWeekday: 390, wakeWeekend: 480, bedtime: 1350)][round % 3]
            var settings = ReminderSettings()
            settings.followUpCount = Int.random(in: 0...3, using: &rng)
            settings.followUpMinutes = [30, 60, 90].randomElement(using: &rng)!
            settings.lastCall = Bool.random(using: &rng)
            let base = engine(schedule)
            let startText = "2026-10-25 12:00", days = 20 // crosses the end of daylight saving
            let plain = base.clock(newYork)
            var sleep: [Date: (DayKey, Date)] = [:], realWake: [DayKey: (known: Date, wake: Date)] = [:]
            for offset in 1..<days where Int.random(in: 0..<3, using: &rng) > 0 {
                let day = key("2026-10-25").adding(days: offset)
                let usual = plain.instant(on: day, minutes: schedule.wake(on: day))
                let wake = usual.addingTimeInterval(Double(Int.random(in: -80...180, using: &rng)) * 60)
                let known = wake.addingTimeInterval(Double(Int.random(in: 1...120, using: &rng)) * 60)
                sleep[known] = (day, wake)
                realWake[day] = (known, wake)
            }
            var opens: [Date: [DentalTask]] = [:]
            for m in 1..<(days * 1440) where Int.random(in: 0..<300, using: &rng) == 0 {
                opens[at(startText).addingTimeInterval(Double(m) * 60)] = [DentalTask.allCases.randomElement(using: &rng)!]
            }
            let r = simulate(from: startText, minutes: days * 1440, engine: base, settings: settings, opens: opens, sleep: sleep)
            let clock = r.engine.clock(newYork)

            /// What was known just before `date`.
            func snapshot(_ date: Date) -> BrushEngine {
                var e = base
                for (known, value) in sleep where known < date { e.setWake(value.1, source: .health, on: value.0) }
                let c = e.clock(newYork)
                for (time, tasks) in opens where time < date { for t in tasks { e.log.set(t, on: c.day(containing: time), .onTime) } }
                return e
            }
            for d in r.deliveries {
                let e = snapshot(d.date), c = e.clock(newYork)
                let day = d.day ?? c.day(containing: d.date)
                XCTAssertFalse(e.log.remaining(d.routine, on: day).isEmpty, "reminded about a finished routine \(d)")
                XCTAssertLessThan(d.date, e.window(d.routine, on: day, c).closes, "reminded after the window closed \(d)")
            }
            XCTAssertEqual(Set(r.alerts.map { clock.day(containing: $0) }).count, r.alerts.count, "more than one wake alert in a day")
            var day = key("2026-10-26")
            while day < key("2026-11-13") {
                for routine in Routine.allCases {
                    let e = snapshot(clock.end(of: day)), c = e.clock(newYork)
                    let window = e.window(routine, on: day, c)
                    let first = window.opens.addingTimeInterval(Double(settings.delay(routine)) * 60)
                    guard !snapshot(first.addingTimeInterval(121 * 60)).log.remaining(routine, on: day).isEmpty else { continue }
                    let heard = r.deliveries.contains { $0.routine == routine && $0.date <= window.closes && (($0.day ?? c.day(containing: $0.date)) == day) }
                        || (routine == .morning && r.alerts.contains { c.day(containing: $0) == day })
                    XCTAssertTrue(heard, "round \(round): silent \(routine) on \(day)")
                }
                day = day.adding(days: 1)
            }
        }
    }

    func testReminderFollowsWallClockInNewTimeZone() {
        // Scheduled in New York, never reopened, delivered at 8:10 London time.
        let center = FakeNotificationCenter()
        center.apply(plan("2026-12-23 12:00").notifications)
        let london = TimeZone(identifier: "Europe/London")!
        XCTAssertTrue(center.deliver(at: at("2026-12-25 08:10", london), zone: london).contains { $0.id.contains("main.morning") })
    }

    func testActionDay() {
        let clock = engine().clock(newYork)
        let r = { (day: String, now: String) in ActionResolver.day(reminderDay: key(day), now: at(now), clock: clock) }
        XCTAssertEqual(r("2026-12-23", "2026-12-23 21:31"), wed)
        XCTAssertEqual(r("2026-12-23", "2026-12-24 01:50"), wed) // tapped after midnight, still the same evening
        XCTAssertNil(r("2026-12-23", "2026-12-24 07:30")) // another day: never guess
        XCTAssertNil(r("2026-12-20", "2026-12-24 07:30"))
    }
}
