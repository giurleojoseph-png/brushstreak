import ActivityKit
import AppIntents
import SwiftUI

/// The countdown on the Lock Screen and in the Dynamic Island.
struct CountdownAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var opens: Date
        var closes: Date
        /// Raw names of the tasks that are done.
        var done: [String]
    }

    var routine: Routine
    /// "2026-12-23", so a countdown is never reused for another day.
    var dayText: String
    var streak: Int
}

/// Logs one task from the countdown. iOS runs it inside the app, without opening it.
struct LogTaskIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Log a task"
    static let isDiscoverable = false

    @Parameter(title: "Task") var task: String
    @Parameter(title: "Day") var day: String

    init() {}

    init(task: DentalTask, dayText: String) {
        self.task = task.rawValue
        self.day = dayText
    }

    /// Set by the app at launch. The widget only draws the button and never runs this.
    @MainActor static var handler: ((DentalTask, DayKey) async -> Void)?

    func perform() async throws -> some IntentResult {
        if let task = DentalTask(rawValue: task), let day = DayKey(day) {
            await Self.handler?(task, day)
        }
        return .result()
    }
}

struct CountdownBanner: View {
    let attributes: CountdownAttributes
    let state: CountdownAttributes.ContentState
    let isOver: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                SkyMarker(routine: attributes.routine, size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    CountdownText(state: state, isOver: isOver)
                        .font(.rounded(30, .bold))
                    Text(isOver ? "The \(attributes.routine.title.lowercased()) window closed" : "left this \(attributes.routine == .morning ? "morning" : "night")")
                        .font(.rounded(14, .semibold))
                        .opacity(0.9)
                }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").foregroundStyle(Theme.sun)
                    Text("\(attributes.streak)")
                }
                .font(.rounded(20, .bold))
            }
            if !isOver { CountdownButtons(attributes: attributes, state: state) }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background { SkyBackground(routine: attributes.routine) }
    }
}

struct CountdownText: View {
    let state: CountdownAttributes.ContentState
    let isOver: Bool

    var body: some View {
        if isOver {
            Text("0:00").monospacedDigit()
        } else {
            Text(timerInterval: min(state.opens, state.closes)...state.closes, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.leading)
        }
    }
}

struct CountdownButtons: View {
    let attributes: CountdownAttributes
    let state: CountdownAttributes.ContentState

    var body: some View {
        HStack(spacing: 10) {
            ForEach(attributes.routine.tasks) { task in
                // A finished task is plain text: iOS fades disabled buttons until they are hard to read.
                if state.done.contains(task.rawValue) {
                    pill(task.isBrushing ? "Brushed" : "Flossed", icon: "checkmark.circle.fill",
                         text: Color(hex: 0x0F2330), fill: 0.95)
                } else {
                    Button(intent: LogTaskIntent(task: task, dayText: attributes.dayText)) {
                        pill(task.title, icon: "circle", text: .white, fill: 0.2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func pill(_ title: String, icon: String, text: Color, fill: Double) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(title)
        }
        .font(.rounded(16, .bold))
        .foregroundStyle(text)
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(.white.opacity(fill), in: Capsule())
    }
}
