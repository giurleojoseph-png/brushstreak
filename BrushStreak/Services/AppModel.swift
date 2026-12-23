import Combine
import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Everything the sleep screens need to know.
struct SleepInfo: Equatable {
    /// The user went through Apple's permission screen.
    var isConnected = false
    /// Adjust the usual hours from recent nights.
    var learns = true
    var nightsFound = 0
    var lastSleep: SleepSession?
    var problem: String?
}

/// The single source of truth. Screens, notification actions and sleep updates all go through here.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel.make()

    @Published private(set) var engine: BrushEngine
    @Published private(set) var today: DayKey
    @Published private(set) var reminders: ReminderSettings
    @Published private(set) var reminderStatus = NotificationService.Status()
    @Published private(set) var sleep = SleepInfo()
    /// Goes up each time a day becomes perfect.
    @Published private(set) var celebrations = 0
    @Published private(set) var isSetUp: Bool
    @Published var errorMessage: String?

    /// When this copy stops opening and has to be renewed from the Mac. Nil if it never does.
    let expires: Date?

    let notifications = NotificationService()
    private let sleepService = SleepService()
    private let store: CompletionStore?
    private let defaults: UserDefaults
    /// False for previews and screenshots, which must not touch real reminders.
    private let isLive: Bool
    private var observers: [NSObjectProtocol] = []

    private enum Key {
        static let reminders = "reminders.v2"
        static let schedule = "schedule.v1"
        static let sleepConnected = "sleepConnected"
        static let sleepLearns = "sleepLearns"
        static let isSetUp = "isSetUp"
        static let wakeAlertDay = "wakeAlertDay"
    }

    private static func make() -> AppModel {
        #if DEBUG
        if let demo = Demo.model() { return demo }
        Demo.resetIfAsked()
        #endif
        return AppModel()
    }

    init(store injectedStore: CompletionStore? = nil, defaults: UserDefaults = .standard, isLive: Bool = true) {
        self.defaults = defaults
        self.isLive = isLive
        expires = isLive ? InstallExpiry.ofThisApp : Date().addingTimeInterval(6.2 * 86_400)
        reminders = Self.read(ReminderSettings.self, Key.reminders, defaults) ?? ReminderSettings()
        isSetUp = defaults.bool(forKey: Key.isSetUp)
        var engine = BrushEngine(schedule: Self.read(SleepSchedule.self, Key.schedule, defaults) ?? .standard)

        var problem: String?
        var opened = injectedStore
        if opened == nil {
            do {
                opened = try CompletionStore()
            } catch {
                // Never erase or replace a database that will not open.
                problem = "Your history could not be opened, so changes cannot be saved. Restart the app. (\(error.localizedDescription))"
            }
        }
        store = opened
        if let opened {
            do {
                engine.log = try opened.loadLog()
                engine.facts = try opened.loadFacts()
            } catch {
                problem = "Your history could not be read. (\(error.localizedDescription))"
            }
        }
        self.engine = engine
        today = engine.today(at: Date(), .current)
        errorMessage = problem
        sleep.isConnected = defaults.bool(forKey: Key.sleepConnected)
        sleep.learns = defaults.object(forKey: Key.sleepLearns) as? Bool ?? true

        if !isLive {
            reminderStatus = NotificationService.Status(authorization: .authorized, pendingCount: ReminderPlanner.capacity,
                                                        next: Date().addingTimeInterval(68 * 60))
        }

        let names: [Notification.Name] = [
            .NSCalendarDayChanged, .NSSystemTimeZoneDidChange, UIApplication.significantTimeChangeNotification,
        ]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in await self?.refresh() }
            }
        }
    }

    var clock: DayClock { engine.clock(.current) }
    var firstDay: DayKey? { engine.log.recordedDays.first }

    func state(at now: Date) -> WidgetState { WidgetState(engine: engine, at: now, timeZone: .current) }

    private static func read<Value: Decodable>(_ type: Value.Type, _ key: String, _ defaults: UserDefaults) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func write<Value: Encodable>(_ value: Value, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    // MARK: Logging tasks

    /// What a tap on a task needs before it can be logged.
    enum TapQuestion: Identifiable, Equatable {
        case tooEarly(DentalTask, opens: Date)
        case tooLate(DentalTask, closed: Date)

        var id: String {
            switch self {
            case .tooEarly(let task, _): return "early.\(task.rawValue)"
            case .tooLate(let task, _): return "late.\(task.rawValue)"
            }
        }
    }

    /// Logs or clears a task for today, or returns the question to ask first.
    func tap(_ task: DentalTask) -> TapQuestion? {
        let now = Date()
        if engine.log.isDone(task, on: today) {
            mark([task], on: today, nil)
            return nil
        }
        let window = engine.window(task.routine, on: today, clock)
        if window.accepts(now) {
            mark([task], on: today, .onTime)
            return nil
        }
        return now < window.opens ? .tooEarly(task, opens: window.opens) : .tooLate(task, closed: window.closes)
    }

    /// Changes any day. Used by taps, the questions above and the history screen.
    func mark(_ tasks: [DentalTask], on day: DayKey, _ mark: CompletionLog.Mark?, doneAt: Date = Date()) {
        let wasPerfect = engine.log.isPerfect(day)
        guard save(tasks, on: day, mark, doneAt: doneAt) else { return }
        if !wasPerfect, engine.log.isPerfect(day) {
            celebrations += 1
            Haptics.success()
        } else {
            Haptics.tap()
        }
        refreshInBackground()
    }

    /// The timer ran out. What counts is when brushing started.
    func finishBrushing(_ routine: Routine, on day: DayKey, startedAt: Date) {
        guard engine.log.mark(routine.brush, on: day) != .onTime else { return }
        let window = engine.window(routine, on: day, clock)
        mark([routine.brush], on: day, window.accepts(startedAt) ? .onTime : .late, doneAt: startedAt)
    }

    @discardableResult
    private func save(_ tasks: [DentalTask], on day: DayKey, _ mark: CompletionLog.Mark?, doneAt: Date) -> Bool {
        guard let store else {
            errorMessage = "Your history is not available, so this was not saved. Restart the app."
            return false
        }
        do {
            try store.set(tasks, on: day, mark, doneAt: doneAt, timeZone: .current)
            for task in tasks { engine.log.set(task, on: day, mark) }
            return true
        } catch {
            errorMessage = "This was not saved. \(error.localizedDescription)"
            return false
        }
    }

    // MARK: Waking up and going to bed

    func wokeUpNow() { setWake(Date(), source: .tapped) }

    func correctWake(_ date: Date) { setWake(date, source: .edited) }

    private func setWake(_ date: Date, source: WakeSource) {
        guard engine.setWake(date, source: source, on: today) else { return }
        saveFacts(on: today)
        Haptics.success()
        refreshInBackground()
    }

    /// Opens tonight's window now, for an early night.
    func goingToBedEarly() {
        var facts = engine.facts(on: today)
        facts.nightOpenedAt = Date()
        engine.facts[today.description] = facts
        saveFacts(on: today)
        Haptics.tap()
        refreshInBackground()
    }

    private func saveFacts(on day: DayKey) {
        guard let store else { return }
        do {
            try store.save(engine.facts(on: day), on: day)
            let engine = self.engine, clock = self.clock
            for task in try store.improveMarks(on: day, window: { engine.window($0, on: day, clock) }) {
                self.engine.log.set(task, on: day, .onTime)
            }
        } catch {
            errorMessage = "This was not saved. \(error.localizedDescription)"
        }
    }

    // MARK: Settings

    func updateReminders(_ change: (inout ReminderSettings) -> Void) {
        var copy = reminders
        change(&copy)
        guard copy != reminders else { return }
        reminders = copy
        write(copy, Key.reminders)
        refreshInBackground()
    }

    /// Hours chosen by hand. Learning is switched off so they stay put.
    func setSchedule(_ schedule: SleepSchedule) {
        guard schedule != engine.schedule else { return }
        guard schedule.isUsable else {
            errorMessage = "Leave at least two hours between your bedtime and your wake-up time."
            return
        }
        if sleep.learns { setLearns(false) }
        engine.schedule = schedule
        write(schedule, Key.schedule)
        refreshInBackground()
    }

    func setLearns(_ learns: Bool) {
        sleep.learns = learns
        defaults.set(learns, forKey: Key.sleepLearns)
        if learns { Task { await refreshSleep() } }
    }

    func finishSetUp() {
        isSetUp = true
        defaults.set(true, forKey: Key.isSetUp)
        refreshInBackground()
    }

    // MARK: Sleep data

    var sleepIsAvailable: Bool { SleepService.isAvailable }

    func connectSleep() async {
        do {
            try await sleepService.requestAccess()
            sleep.isConnected = true
            defaults.set(true, forKey: Key.sleepConnected)
            startSleepUpdates()
            await refreshSleep()
        } catch {
            sleep.problem = "Apple Health did not answer. \(error.localizedDescription)"
        }
    }

    /// Called at every launch, including launches iOS makes in the background.
    func startSleepUpdates() {
        guard isLive, sleep.isConnected else { return }
        sleepService.startUpdates { [weak self] in await self?.refreshSleep() }
    }

    func refreshSleep() async {
        guard isLive, sleep.isConnected else { return }
        do {
            let samples = try await sleepService.samples(since: Date().addingTimeInterval(-28 * 86_400))
            sleep.problem = nil
            apply(samples)
        } catch {
            // Health data is locked while the phone is locked. The next unlock tries again.
        }
        await refresh()
    }

    func apply(_ samples: [SleepSample], now: Date = Date()) {
        let zone = TimeZone.current
        let sessions = SleepAnalyzer.sessions(from: samples).filter { $0.end <= now }
        var schedule = engine.schedule
        var sleeps = SleepAnalyzer.mainSleeps(sessions, schedule: schedule, timeZone: zone)
        if sleep.learns {
            // Twice, because better hours can also sort sleeps into days better.
            for _ in 0..<2 {
                let recent = sleeps.filter { $0.key.days(until: today) <= 21 }
                schedule = SleepAnalyzer.learnedSchedule(from: recent, current: schedule, timeZone: zone)
                sleeps = SleepAnalyzer.mainSleeps(sessions, schedule: schedule, timeZone: zone)
            }
            if schedule != engine.schedule {
                engine.schedule = schedule
                write(schedule, Key.schedule)
            }
        }
        sleep.nightsFound = sleeps.count
        sleep.lastSleep = sleeps.max { $0.key < $1.key }?.value
        for (day, session) in sleeps where day.days(until: today) <= 2 {
            if engine.setWake(session.end, source: .health, on: day) { saveFacts(on: day) }
        }
    }

    // MARK: Keeping everything in step

    /// Cheap check used by a timer while the app is open.
    func refreshIfDayChanged() {
        if clock.day(containing: Date()) != today { refreshInBackground() }
    }

    func becameActive() async {
        await refresh()
        await refreshSleep()
    }

    /// Asks iOS for time to finish, in case the user leaves the app right after a tap.
    func refreshInBackground() {
        let extraTime = BackgroundTime()
        Task { @MainActor in
            await refresh()
            extraTime.end()
        }
    }

    /// Recalculates the day, the widget and the pending notifications from saved data.
    func refresh() async {
        let now = Date()
        let clock = self.clock
        let day = clock.day(containing: now)
        if today != day { today = day }
        guard isLive else { return }

        if let group = WidgetSnapshot.appGroupID {
            WidgetSnapshot(engine: engine).save(to: UserDefaults(suiteName: group))
            WidgetCenter.shared.reloadAllTimelines()
        }

        // If the history is unavailable, keep whatever is scheduled instead of guessing.
        guard store != nil, isSetUp else { return }
        // Runs beside the reminders, so neither waits for the other.
        async let countdown: Void = LiveCountdown.refresh(state(at: now), canStart: UIApplication.shared.applicationState == .active)
        let sent = defaults.string(forKey: Key.wakeAlertDay).flatMap { DayKey($0) }
        let plan = ReminderPlanner.plan(now: now, timeZone: clock.timeZone, engine: engine, settings: reminders, wakeAlertSentFor: sent)
        if let alert = plan.wakeAlert {
            // Marked first, so two refreshes at the same moment cannot send it twice.
            defaults.set(alert.day.description, forKey: Key.wakeAlertDay)
            // With the app open the countdown is already on screen.
            if UIApplication.shared.applicationState != .active, await !notifications.send(alert) {
                defaults.removeObject(forKey: Key.wakeAlertDay)
            }
        }
        reminderStatus = await notifications.sync(plan.notifications)
        if reminderStatus.isAllowed, let expires { await notifications.scheduleRenewal(expires, now: now) }

        let log = engine.log
        await notifications.clearDelivered { routine, reminderDay, deliveredAt in
            let reminderDay = reminderDay ?? clock.day(containing: deliveredAt)
            return log.remaining(routine, on: reminderDay).isEmpty
                || ActionResolver.day(reminderDay: reminderDay, now: now, clock: clock) == nil
        }
        await countdown
    }

    // MARK: Notifications

    func enableReminders() async {
        _ = await notifications.requestPermission()
        await refresh()
        if reminderStatus.authorization == .notDetermined {
            // Before setup is finished `refresh` skips the reminders, so ask for the status here.
            reminderStatus = await notifications.sync([])
        }
    }

    func sendTest() async {
        do {
            let routine = engine.focus(on: today, at: Date(), clock)
            try await notifications.scheduleTest(routine: routine, day: today)
        } catch {
            errorMessage = "The test could not be scheduled. \(error.localizedDescription)"
        }
    }

    /// A button on the Lock Screen countdown.
    func logFromCountdown(_ task: DentalTask, on day: DayKey) async {
        let now = Date()
        if day == clock.day(containing: now), !engine.log.isDone(task, on: day) {
            let window = engine.window(task.routine, on: day, clock)
            save([task], on: day, window.accepts(now) ? .onTime : .late, doneAt: now)
        }
        await refresh()
    }

    func handleNotification(action: String, routine: Routine, day: DayKey?, deliveredAt: Date) async {
        let tasks: [DentalTask]
        switch action {
        case NotificationService.Action.both: tasks = routine.tasks
        case NotificationService.Action.brush: tasks = [routine.brush]
        case NotificationService.Action.floss: tasks = [routine.floss]
        default: return // Tapped to open, or dismissed.
        }
        let now = Date()
        let clock = self.clock
        let reminderDay = day ?? clock.day(containing: deliveredAt)
        if let target = ActionResolver.day(reminderDay: reminderDay, now: now, clock: clock) {
            let open = tasks.filter { !engine.log.isDone($0, on: target) }
            let window = engine.window(routine, on: target, clock)
            let onTime = window.accepts(now)
            save(open, on: target, onTime ? .onTime : .late, doneAt: now)
            if !onTime, !open.isEmpty, isLive {
                await notifications.notify("Logged as late", "The \(routine.title.lowercased()) window had closed. If you did it in time, open BrushStreak and correct it.")
            }
        } else if isLive {
            await notifications.notify("Nothing was logged", "That reminder was from an earlier day. Open History in BrushStreak to correct that day.")
        }
        await refresh()
    }
}

/// Holds one iOS background-time request and makes sure it is ended exactly once.
@MainActor
private final class BackgroundTime {
    private var token = UIBackgroundTaskIdentifier.invalid

    init() {
        token = UIApplication.shared.beginBackgroundTask(withName: "Update reminders") {
            Task { @MainActor in self.end() }
        }
    }

    func end() {
        guard token != .invalid else { return }
        UIApplication.shared.endBackgroundTask(token)
        token = .invalid
    }
}
