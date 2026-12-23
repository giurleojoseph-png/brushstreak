import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @State private var timerSession: TimerSession?
    @State private var question: AppModel.TapQuestion?
    @State private var isEditingWake = false
    @State private var detailDay: DayKey?
    @State private var celebration: Int?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            page(model.state(at: timeline.date), timeline.date)
        }
        .background(Theme.background.ignoresSafeArea())
        .overlay {
            if let celebration { Celebration().id(celebration).ignoresSafeArea() }
        }
        .onChange(of: model.celebrations) { _, count in celebration = count }
        .fullScreenCover(item: $timerSession) { TimerView(session: $0) }
        .sheet(isPresented: $isEditingWake) {
            WakeEditor().presentationDetents([.medium])
        }
        .sheet(item: $detailDay) { day in
            DayDetailView(day: day).presentationDetents([.medium, .large])
        }
        .confirmationDialog(questionTitle, isPresented: asksQuestion, titleVisibility: .visible, presenting: question) { question in
            switch question {
            case .tooEarly(let task, _):
                Button("I'm going to bed now") {
                    model.goingToBedEarly()
                    model.mark([task], on: model.today, .onTime)
                }
            case .tooLate(let task, _):
                Button("Yes, it was in time") { model.mark([task], on: model.today, .onTime) }
                Button("No, log it as late") { model.mark([task], on: model.today, .late) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func page(_ state: WidgetState, _ now: Date) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                header(state)
                ReminderNotice()
                SkyHero(state: state, now: now, facts: model.engine.facts(on: state.day),
                        onWake: { model.wokeUpNow() },
                        onEditWake: { isEditingWake = true },
                        onEarlyNight: { model.goingToBedEarly() })
                tiles(state)
                if canStartTimer(state) {
                    PrimaryButton(title: "Start two-minute brush", icon: "timer") {
                        timerSession = TimerSession(routine: state.focus, day: state.day)
                    }
                }
                RoutineRow(routine: other(state.focus), state: state) { detailDay = state.day }
                WeekStrip { detailDay = $0 }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    private func header(_ state: WidgetState) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(state.day.formatted("EEEE"))
                    .font(.rounded(32, .bold))
                    .foregroundStyle(Theme.ink)
                Text(state.day.formatted("MMMMd"))
                    .font(.rounded(16, .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            StreakBadge(streak: state.streak)
        }
        .padding(.top, 10)
    }

    private func tiles(_ state: WidgetState) -> some View {
        HStack(spacing: 14) {
            ForEach(state.focus.tasks) { task in
                TaskTile(task: task, mark: state.marks[task], routineState: state.state(of: state.focus)) {
                    question = model.tap(task)
                }
            }
        }
    }

    private func canStartTimer(_ state: WidgetState) -> Bool {
        guard state.marks[state.focus.brush] == nil else { return false }
        switch state.state(of: state.focus) {
        case .open, .asleep: return true
        default: return false
        }
    }

    private func other(_ routine: Routine) -> Routine { routine == .morning ? .night : .morning }

    private var asksQuestion: Binding<Bool> {
        Binding(get: { question != nil }, set: { if !$0 { question = nil } })
    }

    private var questionTitle: String {
        switch question {
        case .tooEarly(_, let opens):
            return "The night window opens at \(clockText(opens)). Brushing earlier doesn't count, unless you're going to bed early."
        case .tooLate(let task, let closed):
            return "The \(task.routine.title.lowercased()) window closed at \(clockText(closed)). Did you \(task.title.lowercased()) before then?"
        case nil:
            return ""
        }
    }
}

// MARK: - Sky

struct SkyHero: View {
    let state: WidgetState
    let now: Date
    let facts: DayFacts
    let onWake: () -> Void
    let onEditWake: () -> Void
    let onEarlyNight: () -> Void

    private var routine: Routine { state.focus }
    private var window: BrushWindow { state.window(routine) }
    private var current: RoutineState { state.state(of: routine) }

    private var progress: Double {
        switch current {
        case .asleep, .upcoming: return 0
        case .done, .missed: return 1
        case .open: return min(max(now.timeIntervalSince(window.opens) / window.closes.timeIntervalSince(window.opens), 0), 1)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topRow
            ZStack(alignment: .bottom) {
                arc
                message.padding(.bottom, 4)
            }
            .frame(height: 172)
            HStack {
                Text(clockText(window.opens))
                Spacer()
                Text(clockText(window.closes))
            }
            .font(.rounded(14, .semibold))
            .foregroundStyle(.white)
            // Leaves room for the sun or moon when it sits on the horizon.
            .padding(.top, 19)
            action
        }
        .padding(20)
        .background { SkyBackground(routine: routine) }
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .animation(.easeInOut(duration: 0.5), value: routine)
    }

    private var topRow: some View {
        HStack {
            Text("\(routine.title) window")
                .font(.rounded(17, .bold))
                .foregroundStyle(.white)
            Spacer()
            if routine == .morning, facts.wake != nil || now >= window.opens {
                Button(action: onEditWake) {
                    HStack(spacing: 5) {
                        Text(facts.wake == nil ? "Up at \(clockText(window.opens))?" : "Up at \(clockText(window.opens))")
                        Image(systemName: "pencil")
                    }
                    .font(.rounded(14, .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(.white.opacity(0.18), in: Capsule())
                }
                .accessibilityLabel("Woke up at \(clockText(window.opens)). Change")
            }
        }
        .frame(minHeight: 34)
    }

    private var arc: some View {
        GeometryReader { geometry in
            let rect = CGRect(origin: .zero, size: geometry.size)
            ZStack {
                SkyArc(progress: 1)
                    .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 9]))
                SkyArc(progress: progress)
                    .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .opacity(progress > 0 ? 1 : 0)
                SkyMarker(routine: routine)
                    .position(SkyArc.point(progress, in: rect, inset: 16))
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var message: some View {
        switch current {
        case .open(let closes):
            big(countdownText(closes.timeIntervalSince(now)), "left to \(taskNames)")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(spoken(closes.timeIntervalSince(now))) left to \(taskNames)")
        case .asleep:
            words("Rest up", "Your 5 hours start\nwhen you wake up.")
        case .upcoming(let opens):
            big(countdownText(opens.timeIntervalSince(now)), "until it opens")
        case .done:
            if state.isPerfect {
                words("Perfect day", "All four, all in time.")
            } else {
                words("Done for today", "A new streak can\nstart tomorrow.")
            }
        case .missed(let closed):
            words("Window closed", "It ended at \(clockText(closed)).")
        }
    }

    private func big(_ text: String, _ caption: String) -> some View {
        VStack(spacing: 2) {
            Text(text)
                .font(.rounded(50, .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(caption).font(.rounded(16, .semibold)).opacity(0.92)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 44)
    }

    private func words(_ title: String, _ caption: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.rounded(32, .bold)).minimumScaleFactor(0.6).lineLimit(1)
            Text(caption).font(.rounded(16, .semibold)).multilineTextAlignment(.center).opacity(0.92)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 44)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var action: some View {
        if case .asleep = current {
            glass("I'm up", "sun.max.fill", onWake)
        } else if case .upcoming = current {
            glass("Going to bed early", "bed.double.fill", onEarlyNight)
        } else if case .open = current, routine == .morning, facts.wake == nil {
            glass("I just woke up", "sun.max.fill", onWake)
        }
    }

    private func glass(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.rounded(16, .bold))
                .foregroundStyle(Color(hex: 0x0F2330))
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(.white.opacity(0.94), in: Capsule())
        }
        .buttonStyle(PressStyle())
        .padding(.top, 16)
    }

    private var taskNames: String {
        state.remaining(routine).map { $0.title.lowercased() }.joined(separator: " and ")
    }

    private func spoken(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int(seconds / 60))
        return minutes >= 60 ? "\(minutes / 60) hours \(minutes % 60) minutes" : "\(minutes) minutes"
    }
}

// MARK: - Tiles

struct TaskTile: View {
    let task: DentalTask
    let mark: CompletionLog.Mark?
    let routineState: RoutineState
    let action: () -> Void

    private var isLocked: Bool {
        if case .upcoming = routineState { return mark == nil }
        return false
    }

    private var subtitle: String {
        switch mark {
        case .onTime: return "In time"
        case .late: return "Late"
        case nil:
            if case .upcoming(let opens) = routineState { return "Opens \(clockText(opens))" }
            if case .missed = routineState { return "Not logged" }
            return task.isBrushing ? "Two minutes" : "Every gap"
        }
    }

    private var isOnTime: Bool { mark == .onTime }
    private var foreground: Color { isOnTime ? Theme.onMint : Theme.ink }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    TaskIcon(task: task)
                        .foregroundStyle(isOnTime ? Theme.onMint : Theme.mint)
                        .frame(width: 44, height: 44)
                    Spacer()
                    check
                }
                Spacer(minLength: 18)
                Text(task.title).font(.rounded(22, .bold)).foregroundStyle(foreground)
                Text(subtitle)
                    .font(.rounded(15, .medium))
                    .foregroundStyle(isOnTime ? Theme.onMint.opacity(0.85) : mark == .late ? Theme.alert : Theme.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
            .background(isOnTime ? Theme.mint : Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .opacity(isLocked ? 0.6 : 1)
        }
        .buttonStyle(PressStyle())
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: mark)
        .accessibilityLabel("\(task.routine.title) \(task.title.lowercased())")
        .accessibilityValue(mark == nil ? "Not done. \(subtitle)" : "Done. \(subtitle)")
    }

    @ViewBuilder
    private var check: some View {
        if isLocked {
            Image(systemName: "lock.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.secondary)
        } else if mark != nil {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(isOnTime ? Theme.onMint : Theme.alert)
                .transition(.scale.combined(with: .opacity))
        } else {
            Circle().strokeBorder(Theme.line, lineWidth: 2.5).frame(width: 28, height: 28)
        }
    }
}

/// The routine that is not in the spotlight.
struct RoutineRow: View {
    let routine: Routine
    let state: WidgetState
    let action: () -> Void

    private var text: String {
        switch state.state(of: routine) {
        case .asleep: return "Starts when you wake up"
        case .upcoming(let opens): return "Opens at \(clockText(opens))"
        case .open(let closes): return "Open until \(clockText(closes))"
        case .done(let onTime): return onTime ? "Done in time" : "Done, but late"
        case .missed(let closed): return "Closed at \(clockText(closed)). Tap to correct"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                SkyBackground(routine: routine)
                    .frame(width: 46, height: 46)
                    .overlay { SkyMarker(routine: routine, size: 18) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.title).font(.rounded(18, .bold)).foregroundStyle(Theme.ink)
                    Text(text).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                ForEach(routine.tasks) { task in
                    MarkDot(mark: state.marks[task])
                }
            }
            .card(14)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(routine.title). \(text)")
        .accessibilityAddTraits(.isButton)
    }
}

struct MarkDot: View {
    let mark: CompletionLog.Mark?
    var size: CGFloat = 22

    var body: some View {
        switch mark {
        case .onTime:
            Image(systemName: "checkmark.circle.fill").font(.system(size: size, weight: .bold)).foregroundStyle(Theme.mint)
        case .late:
            Image(systemName: "clock.badge.exclamationmark.fill").font(.system(size: size * 0.86, weight: .bold)).foregroundStyle(Theme.alert)
        case nil:
            Circle().strokeBorder(Theme.line, lineWidth: 2.5).frame(width: size, height: size)
        }
    }
}

// MARK: - Week

struct WeekStrip: View {
    @EnvironmentObject private var model: AppModel
    let onSelect: (DayKey) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Last seven days").font(.rounded(17, .bold)).foregroundStyle(Theme.ink)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { index in
                    let day = model.today.adding(days: index - 6)
                    let status = DayStatus(day: day, today: model.today, log: model.engine.log, firstDay: model.firstDay)
                    Button { onSelect(day) } label: { cell(day, status) }
                        .buttonStyle(PressStyle())
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .card()
    }

    private func cell(_ day: DayKey, _ status: DayStatus) -> some View {
        VStack(spacing: 8) {
            Text(day.formatted("EEEEE"))
                .font(.rounded(13, .semibold))
                .foregroundStyle(day == model.today ? Theme.ink : Theme.secondary)
            ZStack {
                ToothShape().fill(status == .perfect ? Theme.mint : Theme.line.opacity(0.7))
                if case .partial = status { mark("xmark") }
                if status == .missed { mark("xmark") }
                if status == .perfect { mark("checkmark") }
            }
            .frame(width: 32, height: 32)
        }
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted("EEEEMMMMd"))
        .accessibilityValue(status.spoken)
    }

    private func mark(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(name == "checkmark" ? Theme.onMint : Theme.secondary)
            .offset(y: -5)
    }
}

extension DayStatus {
    var spoken: String {
        switch self {
        case .perfect: return "Perfect"
        case .partial(let count): return "\(count) of 4 done, not perfect"
        case .inProgress(let count): return "Today, \(count) of 4 done"
        case .missed: return "Missed"
        case .future: return "Upcoming"
        case .untracked: return "No record"
        }
    }
}

// MARK: - Wake-up time

struct WakeEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var time = Date()

    private var latest: Date { Date() }

    /// Reaches back before the usual start of the day, for very early alarms. Never later than
    /// `latest`, because an upside-down range would crash.
    private var earliest: Date {
        min(model.clock.usualStart(of: model.today).addingTimeInterval(-3 * 3600), Date().addingTimeInterval(-60))
    }

    private var source: String {
        switch model.engine.facts(on: model.today).wakeSource {
        case .usual: return "This is your usual hour. No sleep data has arrived for today."
        case .tapped: return "Set when you tapped the button."
        case .health: return "Read from your sleep data in Apple Health."
        case .edited: return "You set this time yourself."
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("When did you wake up?").font(.rounded(24, .bold)).foregroundStyle(Theme.ink).padding(.top, 28)
            Text(source).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            DatePicker("Wake-up time", selection: $time, in: earliest...latest, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxHeight: 170)
            PrimaryButton(title: "Save") {
                model.correctWake(time)
                dismiss()
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .onAppear { time = min(max(model.engine.wake(on: model.today, model.clock), earliest), latest) }
    }
}
