import ActivityKit
import Foundation

/// Keeps the Lock Screen countdown in step with the open window.
///
/// iOS only lets an app start one while the app is on screen. After that it can be updated and
/// ended in the background, and the clock itself keeps running without the app.
@MainActor
enum LiveCountdown {
    static let settingKey = "liveCountdownOn"

    private static var isOn: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    static func refresh(_ state: WidgetState, canStart: Bool) async {
        let running = Activity<CountdownAttributes>.activities
        guard isOn, case .open(let closes) = state.state(of: state.focus) else {
            for activity in running { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }

        let routine = state.focus
        let content = ActivityContent(
            state: CountdownAttributes.ContentState(
                opens: state.window(routine).opens, closes: closes,
                done: routine.tasks.filter { state.marks[$0] != nil }.map(\.rawValue)),
            staleDate: closes)

        var isShown = false
        for activity in running {
            if activity.attributes.routine == routine, activity.attributes.dayText == state.day.description,
               activity.activityState == .active || activity.activityState == .stale {
                isShown = true
                if activity.content.state != content.state { await activity.update(content) }
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard !isShown, canStart, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = CountdownAttributes(routine: routine, dayText: state.day.description, streak: state.streak.current)
        // Failing here only means there is no Lock Screen countdown; reminders are unaffected.
        _ = try? Activity.request(attributes: attributes, content: content)
    }
}
