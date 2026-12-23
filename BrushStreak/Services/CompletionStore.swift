import Foundation
import SwiftData

/// One finished task on one day. Kept only on this device.
@Model
final class TaskCompletion {
    /// "2026-12-23.nightFloss". Unique, so the same task cannot be stored twice for a day.
    @Attribute(.unique) var recordID: String
    var dayText: String
    var taskName: String
    var markName: String
    /// Used to correct "late" if sleep data later shows the window was still open.
    var completedAt: Date
    /// Kept for reference; the day is never recalculated from it.
    var timeZoneName: String

    init(day: DayKey, task: DentalTask, mark: CompletionLog.Mark, completedAt: Date, timeZoneName: String) {
        self.recordID = TaskCompletion.makeID(day: day, task: task)
        self.dayText = day.description
        self.taskName = task.rawValue
        self.markName = mark.rawValue
        self.completedAt = completedAt
        self.timeZoneName = timeZoneName
    }

    static func makeID(day: DayKey, task: DentalTask) -> String { "\(day).\(task.rawValue)" }
}

/// What was known about one day: when the user woke up, and an early bedtime.
@Model
final class DayRecord {
    @Attribute(.unique) var dayText: String
    var wakeAt: Date?
    var wakeSourceName: String
    var nightOpenedAt: Date?

    init(dayText: String, facts: DayFacts) {
        self.dayText = dayText
        self.wakeAt = facts.wake
        self.wakeSourceName = facts.wakeSource.rawValue
        self.nightOpenedAt = facts.nightOpenedAt
    }
}

@MainActor
final class CompletionStore {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(inMemory: Bool = false) throws {
        // The App Group is only for the widget snapshot. The database stays in the app's own
        // folder, so a signing problem with the group can never hide the history.
        let configuration = ModelConfiguration(
            "BrushStreak",
            schema: Schema([TaskCompletion.self, DayRecord.self]),
            isStoredInMemoryOnly: inMemory,
            allowsSave: true,
            groupContainer: .none,
            cloudKitDatabase: .none
        )
        if !inMemory {
            // A new install has no such folder yet, and SwiftData logs errors before it makes one.
            try? FileManager.default.createDirectory(at: configuration.url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
        }
        container = try ModelContainer(for: TaskCompletion.self, DayRecord.self, configurations: configuration)
    }

    func loadLog() throws -> CompletionLog {
        var log = CompletionLog()
        for record in try context.fetch(FetchDescriptor<TaskCompletion>()) {
            guard let day = DayKey(record.dayText), let task = DentalTask(rawValue: record.taskName) else { continue }
            log.set(task, on: day, CompletionLog.Mark(rawValue: record.markName) ?? .late)
        }
        return log
    }

    func loadFacts() throws -> [String: DayFacts] {
        var facts: [String: DayFacts] = [:]
        for record in try context.fetch(FetchDescriptor<DayRecord>()) {
            facts[record.dayText] = DayFacts(wake: record.wakeAt,
                                             wakeSource: WakeSource(rawValue: record.wakeSourceName) ?? .usual,
                                             nightOpenedAt: record.nightOpenedAt)
        }
        return facts
    }

    /// Saves every change together, or none of them. A nil mark removes the task.
    func set(_ tasks: [DentalTask], on day: DayKey, _ mark: CompletionLog.Mark?, doneAt: Date, timeZone: TimeZone) throws {
        try saving {
            for task in tasks {
                let existing = try completion(task, on: day)
                if let mark {
                    if let existing {
                        existing.markName = mark.rawValue
                    } else {
                        context.insert(TaskCompletion(day: day, task: task, mark: mark, completedAt: doneAt,
                                                      timeZoneName: timeZone.identifier))
                    }
                } else if let existing {
                    context.delete(existing)
                }
            }
        }
    }

    func save(_ facts: DayFacts, on day: DayKey) throws {
        try saving {
            let text = day.description
            let matches = try context.fetch(FetchDescriptor<DayRecord>(predicate: #Predicate { $0.dayText == text }))
            if let record = matches.first {
                record.wakeAt = facts.wake
                record.wakeSourceName = facts.wakeSource.rawValue
                record.nightOpenedAt = facts.nightOpenedAt
            } else {
                context.insert(DayRecord(dayText: text, facts: facts))
            }
        }
    }

    /// Turns "late" into "on time" where a corrected window now covers the moment.
    /// Returns the tasks that improved.
    func improveMarks(on day: DayKey, window: (Routine) -> BrushWindow) throws -> [DentalTask] {
        var improved: [DentalTask] = []
        try saving {
            for task in DentalTask.allCases {
                guard let record = try completion(task, on: day), record.markName == CompletionLog.Mark.late.rawValue,
                      BrushEngine.upgraded(.late, doneAt: record.completedAt, window: window(task.routine)) == .onTime else { continue }
                record.markName = CompletionLog.Mark.onTime.rawValue
                improved.append(task)
            }
        }
        return improved
    }

    private func completion(_ task: DentalTask, on day: DayKey) throws -> TaskCompletion? {
        let id = TaskCompletion.makeID(day: day, task: task)
        return try context.fetch(FetchDescriptor<TaskCompletion>(predicate: #Predicate { $0.recordID == id })).first
    }

    private func saving(_ change: () throws -> Void) throws {
        do {
            try change()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
