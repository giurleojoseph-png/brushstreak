import Foundation

enum Routine: String, CaseIterable, Codable, Identifiable, Sendable {
    case morning, night

    var id: String { rawValue }
    var title: String { self == .morning ? "Morning" : "Night" }
    var tasks: [DentalTask] {
        self == .morning ? [.morningBrush, .morningFloss] : [.nightBrush, .nightFloss]
    }
    var brush: DentalTask { tasks[0] }
    var floss: DentalTask { tasks[1] }
}

/// Raw values are saved to disk. Do not rename them.
enum DentalTask: String, CaseIterable, Codable, Identifiable, Sendable {
    case morningBrush, morningFloss, nightBrush, nightFloss

    var id: String { rawValue }
    var routine: Routine {
        self == .morningBrush || self == .morningFloss ? .morning : .night
    }
    var isBrushing: Bool { self == .morningBrush || self == .nightBrush }
    var title: String { isBrushing ? "Brush" : "Floss" }
}

/// Which tasks are done on which day, and whether each was inside its window.
struct CompletionLog: Equatable, Codable, Sendable {
    enum Mark: String, Codable, Sendable { case onTime, late }

    /// Day text → task name → mark.
    private(set) var days: [String: [String: Mark]] = [:]

    init() {}

    func mark(_ task: DentalTask, on day: DayKey) -> Mark? { days[day.description]?[task.rawValue] }

    func isDone(_ task: DentalTask, on day: DayKey) -> Bool { mark(task, on: day) != nil }

    func doneCount(on day: DayKey) -> Int { days[day.description]?.count ?? 0 }

    func remaining(_ routine: Routine, on day: DayKey) -> [DentalTask] {
        routine.tasks.filter { !isDone($0, on: day) }
    }

    /// Every task of the routine is done, and inside its window.
    func isOnTime(_ routine: Routine, on day: DayKey) -> Bool {
        routine.tasks.allSatisfy { mark($0, on: day) == .onTime }
    }

    /// A perfect day needs all four tasks, each inside its window.
    func isPerfect(_ day: DayKey) -> Bool { Routine.allCases.allSatisfy { isOnTime($0, on: day) } }

    var recordedDays: [DayKey] { days.keys.compactMap { DayKey($0) }.sorted() }

    mutating func set(_ task: DentalTask, on day: DayKey, _ mark: Mark?) {
        var marks = days[day.description] ?? [:]
        marks[task.rawValue] = mark
        days[day.description] = marks.isEmpty ? nil : marks
    }
}

struct StreakSummary: Equatable, Sendable {
    var current: Int
    var longest: Int
    var perfectDays: Int
    /// There is a streak, but today is not perfect yet.
    var needsToday: Bool

    /// - Parameter todayFailed: a window has already closed today without being finished.
    init(log: CompletionLog, today: DayKey, todayFailed: Bool = false) {
        let perfect = log.recordedDays.filter { log.isPerfect($0) }

        var longest = 0
        var run = 0
        var previous: DayKey?
        for day in perfect {
            run = previous?.adding(days: 1) == day ? run + 1 : 1
            longest = max(longest, run)
            previous = day
        }

        // An unfinished today does not break a streak while its windows can still be met.
        // Flying west over the date line can leave "tomorrow" already perfect, so count it.
        let perfectSet = Set(perfect)
        var cursor = today
        let tomorrow = today.adding(days: 1)
        if perfectSet.contains(today) {
            if perfectSet.contains(tomorrow) { cursor = tomorrow }
        } else {
            cursor = today.adding(days: -1)
        }
        var current = 0
        if perfectSet.contains(today) || !todayFailed {
            while perfectSet.contains(cursor) {
                current += 1
                cursor = cursor.adding(days: -1)
            }
        }

        self.current = current
        self.longest = longest
        self.perfectDays = perfect.count
        self.needsToday = current > 0 && !perfectSet.contains(today)
    }
}

enum DayStatus: Equatable, Sendable {
    /// Before the first recorded day.
    case untracked
    case future
    /// Today, not finished yet.
    case inProgress(Int)
    case missed
    /// Some tasks missing, or done late.
    case partial(Int)
    case perfect

    init(day: DayKey, today: DayKey, log: CompletionLog, firstDay: DayKey?) {
        let count = log.doneCount(on: day)
        if log.isPerfect(day) {
            self = .perfect
        } else if day > today {
            self = .future
        } else if day == today {
            self = .inProgress(count)
        } else if count > 0 {
            self = .partial(count)
        } else if let firstDay, day >= firstDay {
            self = .missed
        } else {
            self = .untracked
        }
    }
}
