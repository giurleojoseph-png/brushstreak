import SwiftUI
import UserNotifications

/// First launch: the rules, your hours, sleep data and reminders.
struct SetUpView: View {
    @EnvironmentObject private var model: AppModel
    @State private var step = SetUpView.firstStep
    @State private var schedule = SleepSchedule.standard
    @State private var isBusy = false

    private static var firstStep: Int {
        #if DEBUG
        return Demo.setUpStep
        #else
        return 0
        #endif
    }

    private var scheduleIsUsable: Bool { schedule.isUsable }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Theme.mint : Theme.line)
                        .frame(height: 5)
                }
            }
            .padding(.top, 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step + 1) of 4")

            ScrollView {
                Group {
                    switch step {
                    case 0: rules
                    case 1: hours
                    case 2: sleep
                    default: reminders
                    }
                }
                .padding(.top, 26)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)

            buttons.padding(.bottom, 10)
        }
        .padding(.horizontal, 24)
        .background(Theme.background.ignoresSafeArea())
        .onAppear { schedule = model.engine.schedule }
    }

    // MARK: Steps

    private var rules: some View {
        VStack(alignment: .leading, spacing: 22) {
            SkyBackground(routine: .morning)
                .frame(height: 210)
                .overlay(alignment: .bottom) {
                    ZStack {
                        SkyArc(progress: 1).stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 9]))
                        GeometryReader { geometry in
                            SkyMarker(routine: .morning, size: 38)
                                .position(SkyArc.point(0.32, in: CGRect(origin: .zero, size: geometry.size), inset: 16))
                        }
                        ToothShape().fill(.white).frame(width: 84, height: 84).offset(y: 24)
                    }
                    .frame(height: 158)
                    .padding(.horizontal, 26)
                    .padding(.bottom, 18)
                }
                .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                .accessibilityHidden(true)
            title("Keep your teeth on a streak", "Two windows a day. Brush and floss in both, and the day counts.")
            rule(.morning, "Morning", "Within 5 hours of waking up.")
            rule(.night, "Night", "Within the 5 hours before you're usually asleep.")
        }
    }

    private func rule(_ routine: Routine, _ name: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            SkyBackground(routine: routine)
                .frame(width: 50, height: 50)
                .overlay { SkyMarker(routine: routine, size: 20) }
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.rounded(18, .bold)).foregroundStyle(Theme.ink)
                Text(text).font(.rounded(16, .medium)).foregroundStyle(Theme.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var hours: some View {
        VStack(alignment: .leading, spacing: 22) {
            title("When do you usually sleep?", "A rough answer is fine. Your sleep data can fine-tune it later.")
            VStack(spacing: 14) {
                HourPicker(title: "Wake up, weekdays", minutes: $schedule.wakeWeekday)
                HourPicker(title: "Wake up, weekends", minutes: $schedule.wakeWeekend)
                HourPicker(title: "Asleep by", minutes: $schedule.bedtime)
            }
            .font(.rounded(17, .semibold))
            .foregroundStyle(Theme.ink)
            .card()
            Text(scheduleIsUsable
                 ? "For \"Asleep by\", pick the latest time that's still normal for you. Your night window closes then."
                 : "Leave at least two hours between falling asleep and waking up.")
                .font(.subheadline)
                .foregroundStyle(scheduleIsUsable ? Theme.secondary : Theme.alert)
        }
    }

    private var sleep: some View {
        VStack(alignment: .leading, spacing: 22) {
            title("Start the clock when you wake up", "BrushStreak reads your sleep from Apple Health, then gives you 5 hours from the moment you woke up.")
            VStack(alignment: .leading, spacing: 16) {
                Text("If you use a Fitbit, do this first").font(.rounded(17, .bold)).foregroundStyle(Theme.ink)
                line(1, "Open Google Health and tap Connections.")
                line(2, "Tap Apps and services, then Apple Health.")
                line(3, "Tap Get started, agree, and turn on Sleep.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            Text("BrushStreak only reads sleep. Nothing leaves your phone.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            if let problem = model.sleep.problem {
                Text(problem).font(.subheadline).foregroundStyle(Theme.alert)
            }
        }
    }

    private func line(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.rounded(16, .bold)).foregroundStyle(Theme.mint).frame(width: 14)
            Text(text).font(.rounded(16, .medium)).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 22) {
            title("Get a nudge in time", "One when a window opens, a few while something is left, and a last call 45 minutes before it closes.")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("45 minutes left").font(.rounded(17, .bold))
                    Spacer()
                    Text("now").font(.footnote).foregroundStyle(Theme.secondary)
                }
                Text("Still to do: floss. The morning window closes soon.").font(.subheadline)
                HStack(spacing: 8) {
                    ForEach(["Both done", "Brushed", "Flossed"], id: \.self) { name in
                        Text(name)
                            .font(.rounded(14, .bold))
                            .foregroundStyle(Theme.mint)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Theme.mint.opacity(0.12), in: Capsule())
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .card()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example reminder with buttons for both done, brushed and flossed")
            Text("Log from the notification itself. No need to open the app.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
        }
    }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.rounded(31, .bold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text(detail).font(.rounded(17, .medium)).foregroundStyle(Theme.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Buttons

    private var buttons: some View {
        VStack(spacing: 6) {
            switch step {
            case 0:
                PrimaryButton(title: "Get started") { next() }
            case 1:
                PrimaryButton(title: "Continue") {
                    model.setSchedule(schedule)
                    model.setLearns(true)
                    next()
                }
                .disabled(!scheduleIsUsable)
                .opacity(scheduleIsUsable ? 1 : 0.4)
            case 2:
                PrimaryButton(title: "Connect Apple Health", icon: "heart.fill") {
                    run { await model.connectSleep() }
                }
                .disabled(!model.sleepIsAvailable)
                skip { next() }
            default:
                PrimaryButton(title: "Turn on reminders", icon: "bell.fill") {
                    run {
                        await model.enableReminders()
                        model.finishSetUp()
                    }
                }
                skip { model.finishSetUp() }
            }
        }
        .disabled(isBusy)
    }

    private func skip(_ action: @escaping () -> Void) -> some View {
        Button("Not now", action: action)
            .font(.rounded(17, .semibold))
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, minHeight: 46)
    }

    private func next() {
        withAnimation(.easeInOut(duration: 0.25)) { step += 1 }
    }

    private func run(_ work: @escaping () async -> Void) {
        isBusy = true
        Task {
            await work()
            isBusy = false
            if step == 2, model.sleep.problem == nil { next() }
        }
    }
}
