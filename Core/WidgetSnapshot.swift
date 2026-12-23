import Foundation

/// What the app hands to the widget through the shared App Group.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    var engine: BrushEngine

    static let key = "widgetSnapshot.v2"

    /// Set in Info.plist from the BRUSH_BUNDLE_ID build setting, so there is one place to edit.
    static var appGroupID: String? {
        Bundle.main.object(forInfoDictionaryKey: "BrushAppGroupID") as? String
    }

    static func load(from defaults: UserDefaults?) -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save(to defaults: UserDefaults?) {
        guard let defaults, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// Everything a widget shows at one moment.
struct WidgetState: Equatable, Sendable {
    var day: DayKey
    var focus: Routine
    var states: [Routine: RoutineState]
    var windows: [Routine: BrushWindow]
    var marks: [DentalTask: CompletionLog.Mark]
    var streak: StreakSummary
    var isPerfect: Bool

    init(engine: BrushEngine, at date: Date, timeZone: TimeZone) {
        let clock = engine.clock(timeZone)
        let day = clock.day(containing: date)
        self.day = day
        focus = engine.focus(on: day, at: date, clock)
        states = [:]
        windows = [:]
        marks = [:]
        for routine in Routine.allCases {
            states[routine] = engine.state(of: routine, on: day, at: date, clock)
            windows[routine] = engine.window(routine, on: day, clock)
        }
        for task in DentalTask.allCases { marks[task] = engine.log.mark(task, on: day) }
        streak = engine.streak(at: date, timeZone)
        isPerfect = engine.log.isPerfect(day)
    }

    func state(of routine: Routine) -> RoutineState { states[routine]! }
    func window(_ routine: Routine) -> BrushWindow { windows[routine]! }
    func remaining(_ routine: Routine) -> [DentalTask] { routine.tasks.filter { marks[$0] == nil } }
    var doneCount: Int { marks.count }

    /// Now, plus every coming moment at which the widget must look different.
    static func refreshDates(engine: BrushEngine, from now: Date, timeZone: TimeZone, days: Int = 3) -> [Date] {
        [now] + engine.changeDates(after: now, days: days, timeZone)
    }
}
