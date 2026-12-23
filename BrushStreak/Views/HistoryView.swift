import SwiftUI

extension DayKey: Identifiable {
    var id: String { description }
}

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var month: DayKey?
    @State private var selected: DayKey?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    private var shownMonth: DayKey { month ?? model.today.firstOfMonth }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("History")
                    .font(.rounded(32, .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 10)
                    .accessibilityAddTraits(.isHeader)
                stats
                VStack(spacing: 10) {
                    monthHeader
                    calendar
                    legend
                }
                .card()
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .sheet(item: $selected) { day in
            DayDetailView(day: day).presentationDetents([.medium, .large])
        }
    }

    // MARK: Numbers

    private var stats: some View {
        let streak = model.engine.streak(at: Date(), .current)
        return HStack(spacing: 12) {
            stat("Current", streak.current, "flame.fill", Theme.flame)
            stat("Longest", streak.longest, "trophy.fill", Theme.mint)
            stat("Perfect", streak.perfectDays, "checkmark.seal.fill", Theme.mint)
        }
    }

    private func stat(_ title: String, _ value: Int, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundStyle(color)
            Text("\(value)").font(.rounded(30, .bold)).monospacedDigit().foregroundStyle(Theme.ink)
            Text(title).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title == "Perfect" ? "\(value) perfect days" : "\(title) streak, \(value) days")
    }

    // MARK: Calendar

    private var monthHeader: some View {
        HStack {
            Text(shownMonth.formatted("yMMMM")).font(.rounded(19, .bold)).foregroundStyle(Theme.ink)
            Spacer()
            arrow("chevron.left", "Previous month") { month = shownMonth.addingMonths(-1) }
            arrow("chevron.right", "Next month") { month = shownMonth.addingMonths(1) }
                .disabled(shownMonth >= model.today.firstOfMonth)
                .opacity(shownMonth >= model.today.firstOfMonth ? 0.3 : 1)
        }
    }

    private func arrow(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.mint)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }

    private var calendar: some View {
        let firstWeekday = Calendar.current.firstWeekday
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        let blanks = (shownMonth.weekday - firstWeekday + 7) % 7
        let log = model.engine.log, firstDay = model.firstDay
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<7, id: \.self) { index in
                Text(symbols[(index + firstWeekday - 1) % 7])
                    .font(.rounded(13, .semibold))
                    .foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
            }
            // Offsets by 100 keep these ids different from the weekday headers above.
            ForEach(100..<(100 + blanks), id: \.self) { _ in
                Color.clear.frame(height: 44)
            }
            ForEach(0..<shownMonth.daysInMonth, id: \.self) { offset in
                let day = shownMonth.adding(days: offset)
                let status = DayStatus(day: day, today: model.today, log: log, firstDay: firstDay)
                let column = (blanks + offset) % 7
                Button { selected = day } label: {
                    DayCell(day: day, status: status, isToday: day == model.today,
                            joinsLeft: column > 0 && offset > 0 && log.isPerfect(day.adding(days: -1)),
                            joinsRight: column < 6 && offset + 1 < shownMonth.daysInMonth && log.isPerfect(day.adding(days: 1)))
                }
                .buttonStyle(.plain)
                .disabled(status == .future)
                .id(day.id)
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            key("Perfect") { Circle().fill(Theme.mint) }
            key("Partly") { Circle().trim(from: 0, to: 0.5).stroke(Theme.mint, lineWidth: 3).rotationEffect(.degrees(-90)) }
            key("Missed") { Circle().stroke(Theme.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2.5])) }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }

    private func key<Mark: View>(_ text: String, @ViewBuilder _ mark: () -> Mark) -> some View {
        HStack(spacing: 6) {
            mark().frame(width: 13, height: 13)
            Text(text).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
        }
    }
}

private struct DayCell: View {
    let day: DayKey
    let status: DayStatus
    let isToday: Bool
    let joinsLeft: Bool
    let joinsRight: Bool

    var body: some View {
        ZStack {
            if status == .perfect {
                // Neighbouring perfect days join into one bar, so a streak is easy to see.
                HStack(spacing: 0) {
                    Rectangle().fill(joinsLeft ? Theme.mint.opacity(0.28) : Color.clear)
                    Rectangle().fill(joinsRight ? Theme.mint.opacity(0.28) : Color.clear)
                }
                .frame(height: 38)
            }
            background.frame(width: 38, height: 38)
            Text("\(day.day)")
                .font(.rounded(16, isToday ? .heavy : .medium))
                .foregroundStyle(textColor)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted("EEEEMMMMd"))
        .accessibilityValue(status.spoken)
    }

    @ViewBuilder
    private var background: some View {
        switch status {
        case .perfect:
            Circle().fill(Theme.mint)
        case .partial(let count), .inProgress(let count):
            Circle().stroke(Theme.line, lineWidth: 3).padding(1.5)
            Circle()
                .trim(from: 0, to: CGFloat(count) / 4)
                .stroke(Theme.mint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(1.5)
        case .missed:
            Circle().stroke(Theme.secondary.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).padding(1)
        case .future, .untracked:
            Color.clear
        }
    }

    private var textColor: Color {
        switch status {
        case .perfect: return Theme.onMint
        case .future, .untracked: return Theme.secondary.opacity(status == .future ? 0.6 : 1)
        default: return Theme.ink
        }
    }
}

// MARK: - One day

struct DayDetailView: View {
    let day: DayKey
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(day.formatted("EEEEMMMMd")).font(.rounded(24, .bold)).foregroundStyle(Theme.ink)
                        Text(summary).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Button("Done") { dismiss() }.font(.rounded(17, .bold)).foregroundStyle(Theme.mint)
                }
                .padding(.top, 22)
                ForEach(Routine.allCases) { routine in section(routine) }
                Text("Only tasks marked \"In time\" count toward your streak.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private var summary: String {
        if model.engine.log.isPerfect(day) { return "Perfect day" }
        return "\(model.engine.log.doneCount(on: day)) of 4 done"
    }

    private func section(_ routine: Routine) -> some View {
        let window = model.engine.window(routine, on: day, model.clock)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(routine.title).font(.rounded(18, .bold)).foregroundStyle(Theme.ink)
                Spacer()
                if day == model.today {
                    Text("\(clockText(window.opens)) to \(clockText(window.closes))")
                        .font(.rounded(14, .medium))
                        .foregroundStyle(Theme.secondary)
                }
            }
            ForEach(routine.tasks) { task in row(task) }
        }
        .card()
    }

    private func row(_ task: DentalTask) -> some View {
        HStack(spacing: 12) {
            TaskIcon(task: task).foregroundStyle(Theme.mint).frame(width: 26, height: 26)
            Text(task.title).font(.rounded(17, .semibold)).foregroundStyle(Theme.ink)
            Spacer()
            Picker(task.title, selection: choice(task)) {
                Text("Not done").tag(CompletionLog.Mark?.none)
                Text("In time").tag(CompletionLog.Mark?.some(.onTime))
                Text("Late").tag(CompletionLog.Mark?.some(.late))
            }
            .pickerStyle(.menu)
            .tint(model.engine.log.mark(task, on: day) == .onTime ? Theme.mint : Theme.secondary)
            .accessibilityLabel("\(task.routine.title) \(task.title.lowercased())")
        }
        .frame(minHeight: 40)
    }

    private func choice(_ task: DentalTask) -> Binding<CompletionLog.Mark?> {
        Binding(get: { model.engine.log.mark(task, on: day) },
                set: { mark in
                    if mark != model.engine.log.mark(task, on: day) { model.mark([task], on: day, mark) }
                })
    }
}
