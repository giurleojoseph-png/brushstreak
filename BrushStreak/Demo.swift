#if DEBUG
import SwiftUI

/// Fixed sample data for screenshots, used only when a debug build is launched with
/// `-demo morning` and the like. It never touches real data or reminders.
enum Demo {
    static var name: String? { UserDefaults.standard.string(forKey: "demo") }

    /// Automated tests launch with `-resetData 1` to start like a fresh install.
    static func resetIfAsked() {
        guard UserDefaults.standard.bool(forKey: "resetData"), let id = Bundle.main.bundleIdentifier else { return }
        // Launch arguments are missing when iOS starts the app by itself, so store the test's hours.
        let hours = UserDefaults.standard.object(forKey: "schedule.v1")
        UserDefaults.standard.removePersistentDomain(forName: id)
        if let hours { UserDefaults.standard.set(hours, forKey: "schedule.v1") }
        let folder = URL.applicationSupportDirectory
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.lastPathComponent.hasPrefix("BrushStreak.store") {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Timings for the automated tests, which copy this file out of the simulator.
    static func note(_ text: String) {
        let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("notes.txt")
        let line = Data("\(String(format: "%.2f", Date().timeIntervalSince1970)) pid \(ProcessInfo.processInfo.processIdentifier) \(text)\n".utf8)
        guard let handle = try? FileHandle(forWritingTo: file) else { return (try? line.write(to: file)) ?? () }
        handle.seekToEndOfFile()
        handle.write(line)
        try? handle.close()
    }

    static var tab: RootView.Tab {
        switch name {
        case "history": return .history
        case "settings": return .settings
        default: return .today
        }
    }

    static var setUpStep: Int {
        guard let name, name.hasPrefix("setup"), let step = Int(name.dropFirst(5)) else { return 0 }
        return step
    }

    static var timerElapsed: TimeInterval? { name == "timer" ? 47 : nil }

    /// Automated tests launch with `-seedSleep 40`: put eight nights into the simulator's Health
    /// app, the last one ending 40 minutes ago, then read them back like real Fitbit data.
    static var sleepToSeed: [DateInterval]? {
        let minutes = UserDefaults.standard.integer(forKey: "seedSleep")
        guard minutes > 0 else { return nil }
        let up = Date().addingTimeInterval(-Double(minutes) * 60)
        return (0..<8).map { DateInterval(start: up.addingTimeInterval(-Double($0) * 86_400 - 7 * 3600), duration: 7 * 3600) }
    }

    @MainActor
    static func model() -> AppModel? {
        guard let name else { return nil }
        let suite = "demo"
        guard let defaults = UserDefaults(suiteName: suite), let store = try? CompletionStore(inMemory: true) else { return nil }
        defaults.removePersistentDomain(forName: suite)

        let now = Date()
        let plain = DayClock(timeZone: .current)
        let minute = plain.minutes(of: now, on: DayKey(civilDateOf: now, in: .current))
        // Choose sleep hours so that "now" lands in the wanted part of the day.
        let wake: Int
        switch name {
        case "asleep": wake = minute + 40
        case "upcoming", "missed": wake = minute - 6 * 60 - 48
        case "night", "nightlate", "perfect": wake = minute - 14 * 60 - 36
        default: wake = minute - 52
        }
        func wrap(_ value: Int) -> Int { ((value % 1440) + 1440) % 1440 }
        let schedule = SleepSchedule(wakeWeekday: wrap(wake), wakeWeekend: wrap(wake), bedtime: wrap(wake - 8 * 60))
        defaults.set(try? JSONEncoder().encode(schedule), forKey: "schedule.v1")
        defaults.set(false, forKey: "sleepLearns")
        defaults.set(true, forKey: "sleepConnected")
        defaults.set(!name.hasPrefix("setup"), forKey: "isSetUp")

        let engine = BrushEngine(schedule: schedule)
        let today = engine.today(at: now, .current)
        func fill(_ tasks: [DentalTask], _ day: DayKey, _ mark: CompletionLog.Mark = .onTime) {
            try? store.set(tasks, on: day, mark, doneAt: now, timeZone: .current)
        }
        for offset in 1...38 where ![13, 14, 27].contains(offset) { fill(DentalTask.allCases, today.adding(days: -offset)) }
        fill([.morningBrush, .nightBrush], today.adding(days: -13))
        fill(Routine.morning.tasks, today.adding(days: -27))
        switch name {
        case "morning", "history", "settings", "widgets": fill([.morningBrush], today)
        case "upcoming", "night": fill(Routine.morning.tasks, today)
        case "nightlate": fill(Routine.morning.tasks + [.nightBrush], today)
        case "perfect": fill(DentalTask.allCases, today)
        default: break
        }

        let model = AppModel(store: store, defaults: defaults, isLive: false)
        if name != "asleep" {
            let clock = engine.clock(.current)
            let nights = (0..<9).map { offset -> SleepSample in
                let day = today.adding(days: -offset)
                let end = engine.wake(on: day, clock)
                return SleepSample(start: end.addingTimeInterval(-7.4 * 3600), end: end, kind: .asleep)
            }
            model.apply(nights, now: now)
        }
        return model
    }
}

/// The widgets at their real sizes.
struct WidgetGallery: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let now = Date()
        let state = model.state(at: now)
        VStack(spacing: 24) {
            HStack(spacing: 22) {
                face(state, .small, 158, 158, now)
                face(WidgetState(engine: BrushEngine(schedule: .standard), at: now, timeZone: .current), .small, 158, 158, now)
            }
            face(state, .medium, 338, 158, now)
            HStack(spacing: 30) {
                StreakWidgetView(state: state, size: .circular, now: now).frame(width: 72, height: 72)
                StreakWidgetView(state: state, size: .rectangular, now: now).frame(width: 172, height: 76)
            }
            CountdownBanner(
                attributes: CountdownAttributes(routine: state.focus, dayText: state.day.description, streak: state.streak.current),
                state: CountdownAttributes.ContentState(opens: state.window(state.focus).opens, closes: state.window(state.focus).closes,
                                                        done: state.focus.tasks.filter { state.marks[$0] != nil }.map(\.rawValue)),
                isOver: false)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
    }

    private func face(_ state: WidgetState, _ size: WidgetSize, _ width: CGFloat, _ height: CGFloat, _ now: Date) -> some View {
        StreakWidgetView(state: state, size: size, now: now)
            .padding(16)
            .frame(width: width, height: height)
            .background { SkyBackground(routine: state.focus) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
#endif
