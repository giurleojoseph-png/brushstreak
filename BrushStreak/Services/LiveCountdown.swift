import ActivityKit
import Foundation

/// Keeps the Lock Screen countdown in step with the open window.
///
/// iOS only lets an app start one while the app is on screen. After that it can be updated and
/// ended in the background, and the clock itself keeps running without the app.
@MainActor
enum LiveCountdown {
    static let settingKey = "liveCountdownOn"
    /// The window the countdown was last started for, so one the user swiped away stays away.
    private static let startedKey = "liveCountdownStartedFor"

    private static var isLoaded = false

    /// When iOS has just started the app to handle a button, the list of running countdowns can
    /// still be empty. Waits for it once, and only if a countdown was started.
    private static func load() async {
        guard !isLoaded, UserDefaults.standard.string(forKey: startedKey) != nil else { return }
        for _ in 0..<20 where Activity<CountdownAttributes>.activities.isEmpty {
            try? await Task.sleep(for: .milliseconds(100))
        }
        isLoaded = true
    }

    private static var isOn: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    static func refresh(_ state: WidgetState, canStart: Bool) async {
        note("before waiting: \(Activity<CountdownAttributes>.activities.count)")
        await load()
        note("after waiting: \(Activity<CountdownAttributes>.activities.count)")
        defer { note("finished") }
        guard isOn, case .open(let closes) = state.state(of: state.focus) else {
            UserDefaults.standard.removeObject(forKey: startedKey)
            for activity in Activity<CountdownAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }

        let routine = state.focus
        let content = ActivityContent(
            state: CountdownAttributes.ContentState(
                opens: state.window(routine).opens, closes: closes,
                done: routine.tasks.filter { state.marks[$0] != nil }.map(\.rawValue)),
            staleDate: closes)

        func isCurrent(_ activity: Activity<CountdownAttributes>) -> Bool {
            activity.attributes.routine == routine && activity.attributes.dayText == state.day.description
                && (activity.activityState == .active || activity.activityState == .stale)
        }
        for activity in Activity<CountdownAttributes>.activities {
            if !isCurrent(activity) {
                await activity.end(nil, dismissalPolicy: .immediate)
            } else if activity.content.state != content.state {
                await activity.update(content)
                note("updated, done: \(content.state.done)")
            }
        }

        // Looked up again and started without a pause in between, so two refreshes at the same
        // moment cannot start two countdowns.
        let window = "\(state.day).\(routine.rawValue)"
        guard canStart, ActivityAuthorizationInfo().areActivitiesEnabled,
              !Activity<CountdownAttributes>.activities.contains(where: isCurrent),
              UserDefaults.standard.string(forKey: startedKey) != window else { return }
        let attributes = CountdownAttributes(routine: routine, dayText: state.day.description, streak: state.streak.current)
        // Failing here only means there is no Lock Screen countdown. Reminders are unaffected.
        if (try? Activity.request(attributes: attributes, content: content)) != nil {
            UserDefaults.standard.set(window, forKey: startedKey)
        }
    }

    private static func note(_ text: String) {
        #if DEBUG
        Demo.note("countdown " + text)
        #endif
    }
}
