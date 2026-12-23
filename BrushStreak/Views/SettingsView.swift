import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage(Haptics.settingKey) private var hapticsOn = true
    @AppStorage(LiveCountdown.settingKey) private var liveCountdownOn = true
    @State private var testSent = false

    var body: some View {
        NavigationStack {
            Form {
                sleepSection
                hoursSection
                reminderSection
                followUpSection
                lookSection
                if model.reminderStatus.isAllowed { checkSection }
                if let expires = model.expires { renewalSection(expires) }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Settings")
        }
    }

    // MARK: Sleep

    private var sleepSection: some View {
        Section {
            if model.sleep.isConnected {
                LabeledContent("Last sleep", value: lastSleep)
                LabeledContent("Nights found", value: "\(model.sleep.nightsFound)")
                Button("Check for new sleep data") { Task { await model.refreshSleep() } }
            } else if model.sleepIsAvailable {
                Button("Connect Apple Health") { Task { await model.connectSleep() } }
            } else {
                Text("Apple Health is not available on this device.")
            }
            if let problem = model.sleep.problem {
                Text(problem).foregroundStyle(Theme.alert)
            }
        } header: {
            Text("Sleep data")
        } footer: {
            Text(sleepFooter)
        }
    }

    private var lastSleep: String {
        guard let sleep = model.sleep.lastSleep else { return "None yet" }
        return "\(clockText(sleep.start)) to \(clockText(sleep.end))"
    }

    private var sleepFooter: String {
        if model.sleep.isConnected, model.sleep.nightsFound > 0 {
            return "Your morning window starts when your sleep data says you woke up. Fitbit sleep arrives after Google Health syncs, so open Google Health if a night is missing."
        }
        return SleepHelp.text
    }

    // MARK: Hours

    private var hoursSection: some View {
        Section {
            HourPicker(title: "Wake up, weekdays", minutes: schedule(\.wakeWeekday))
            HourPicker(title: "Wake up, weekends", minutes: schedule(\.wakeWeekend))
            HourPicker(title: "Asleep by", minutes: schedule(\.bedtime))
            if model.sleep.isConnected {
                Toggle("Learn from my sleep", isOn: Binding(get: { model.sleep.learns }, set: { model.setLearns($0) }))
            }
        } header: {
            Text("Usual hours")
        } footer: {
            Text("Used until your real wake-up time is known. The morning window is the 5 hours after you wake up. The night window is the 5 hours before you're usually asleep.")
        }
    }

    private func schedule(_ path: WritableKeyPath<SleepSchedule, Int>) -> Binding<Int> {
        Binding(get: { model.engine.schedule[keyPath: path] },
                set: { value in
                    var copy = model.engine.schedule
                    copy[keyPath: path] = value
                    model.setSchedule(copy)
                })
    }

    // MARK: Reminders

    @ViewBuilder
    private var reminderSection: some View {
        if !model.reminderStatus.isAllowed {
            Section { ReminderNotice().listRowInsets(EdgeInsets()) }
        }
        Section("Reminders") {
            Toggle("Morning", isOn: setting(\.morningOn))
            if model.reminders.morningOn {
                Picker("First reminder", selection: setting(\.morningDelay)) {
                    Text("When I wake up").tag(0)
                    ForEach([10, 20, 30, 60], id: \.self) { Text("\($0) minutes after").tag($0) }
                }
            }
            Toggle("Night", isOn: setting(\.nightOn))
            if model.reminders.nightOn {
                Picker("First reminder", selection: setting(\.nightDelay)) {
                    ForEach([0, 60, 120, 180], id: \.self) { delay in
                        Text(nightText(delay)).tag(delay)
                    }
                }
            }
        }
    }

    private func nightText(_ delay: Int) -> String {
        let clock = model.clock
        let opens = model.engine.bedtime(on: model.today, clock).addingTimeInterval(-Double(SleepSchedule.windowMinutes) * 60)
        return clockText(opens.addingTimeInterval(Double(delay) * 60))
    }

    private var followUpSection: some View {
        Section {
            Picker("Follow-ups", selection: setting(\.followUpCount)) {
                Text("Off").tag(0)
                ForEach(1...ReminderSettings.maxFollowUps, id: \.self) { Text("\($0)").tag($0) }
            }
            if model.reminders.followUpCount > 0 {
                Picker("Time between", selection: setting(\.followUpMinutes)) {
                    ForEach([30, 45, 60, 90], id: \.self) { Text("\($0) minutes").tag($0) }
                }
            }
            Toggle("Last call, \(ReminderSettings.lastCallMinutes) minutes before", isOn: setting(\.lastCall))
        } header: {
            Text("If I haven't finished")
        } footer: {
            Text("Sent only while something is left to do, and never after a window closes.")
        }
    }

    private func setting<Value>(_ path: WritableKeyPath<ReminderSettings, Value>) -> Binding<Value> {
        Binding(get: { model.reminders[keyPath: path] },
                set: { value in model.updateReminders { $0[keyPath: path] = value } })
    }

    // MARK: Look, feel and checks

    private var lookSection: some View {
        Section("Look and feel") {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases) { option in Text(option.title).tag(option.rawValue) }
            }
            Toggle("Haptic feedback", isOn: $hapticsOn)
            Toggle("Lock Screen countdown", isOn: $liveCountdownOn)
                .onChange(of: liveCountdownOn) { _, _ in model.refreshInBackground() }
        }
    }

    private var checkSection: some View {
        Section {
            LabeledContent("Scheduled in iOS", value: "\(model.reminderStatus.pendingCount)")
            if let next = model.reminderStatus.next {
                LabeledContent("Next") { Text(next, format: .dateTime.weekday().hour().minute()) }
            }
            if let error = model.reminderStatus.error {
                Text(error).foregroundStyle(Theme.alert)
            }
            Button(testSent ? "Sent. Lock your phone now." : "Send a test in 10 seconds") {
                testSent = true
                Task {
                    await model.sendTest()
                    try? await Task.sleep(for: .seconds(10))
                    testSent = false
                }
            }
            .disabled(testSent)
        } header: {
            Text("Reminder check")
        } footer: {
            Text("The first reminder of each window repeats even if you never open the app. Follow-ups are set about a week ahead and refresh when you open the app or use a notification button. A Focus, including Sleep, can silence them unless you allow BrushStreak in it.")
        }
    }

    private func renewalSection(_ expires: Date) -> some View {
        Section {
            LabeledContent("Opens until") { Text(expires, format: .dateTime.weekday().month().day().hour().minute()) }
        } header: {
            Text("This copy")
        } footer: {
            Text("With a free Apple Account, a copy opens for 7 days. After that, connect this iPhone to your Mac and press Run in Xcode. You get a notification the day before, and your history stays.")
        }
    }
}

enum SleepHelp {
    static let text = "Fitbit: in Google Health, open Connections, then Apps and services, then Apple Health, and turn on Sleep. Then connect Apple Health here. BrushStreak only reads sleep, and nothing leaves your phone."
}

/// A time of day stored as minutes after midnight.
struct HourPicker: View {
    let title: String
    @Binding var minutes: Int

    var body: some View {
        DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
    }

    private var date: Binding<Date> {
        Binding(
            get: {
                // A plain mid-year date, so DST never distorts the picker.
                Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 1, hour: minutes / 60, minute: minutes % 60)) ?? Date()
            },
            set: { value in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: value)
                minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
    }
}
