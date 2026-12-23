import SwiftUI
import WidgetKit

@main
struct BrushStreakWidgetBundle: WidgetBundle {
    var body: some Widget {
        StreakWidget()
        CountdownLiveActivity()
    }
}

struct StreakEntry: TimelineEntry {
    let date: Date
    let state: WidgetState?
}

struct StreakProvider: TimelineProvider {
    private var engine: BrushEngine? {
        WidgetSnapshot.appGroupID.flatMap { WidgetSnapshot.load(from: UserDefaults(suiteName: $0)) }?.engine
    }

    func placeholder(in context: Context) -> StreakEntry { sample }

    func getSnapshot(in context: Context, completion: @escaping (StreakEntry) -> Void) {
        guard let engine else {
            completion(sample)
            return
        }
        completion(entry(engine, Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StreakEntry>) -> Void) {
        guard let engine else {
            completion(Timeline(entries: [StreakEntry(date: Date(), state: nil)], policy: .after(Date().addingTimeInterval(3600))))
            return
        }
        let dates = WidgetState.refreshDates(engine: engine, from: Date(), timeZone: .current)
        completion(Timeline(entries: dates.map { entry(engine, $0) }, policy: .atEnd))
    }

    private func entry(_ engine: BrushEngine, _ date: Date) -> StreakEntry {
        StreakEntry(date: date, state: WidgetState(engine: engine, at: date, timeZone: .current))
    }

    private var sample: StreakEntry {
        let now = Date()
        var engine = BrushEngine(schedule: .standard)
        let today = engine.today(at: now, .current)
        for offset in 1...6 {
            for task in DentalTask.allCases { engine.log.set(task, on: today.adding(days: -offset), .onTime) }
        }
        engine.setWake(now.addingTimeInterval(-48 * 60), source: .health, on: today)
        return entry(engine, now)
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BrushStreakWidget", provider: StreakProvider()) { entry in
            StreakEntryView(entry: entry)
        }
        .configurationDisplayName("BrushStreak")
        .description("Time left to brush and floss, and your streak.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct StreakEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StreakEntry

    private var size: WidgetSize {
        switch family {
        case .systemMedium: return .medium
        case .accessoryCircular: return .circular
        case .accessoryRectangular: return .rectangular
        default: return .small
        }
    }

    var body: some View {
        StreakWidgetView(state: entry.state, size: size, now: entry.date)
            .containerBackground(for: .widget) {
                SkyBackground(routine: entry.state?.focus ?? .morning)
            }
    }
}
