import SwiftUI

enum WidgetSize { case small, medium, circular, rectangular }

/// The widget's face. It lives here so the app can show the same thing.
struct StreakWidgetView: View {
    /// Nil until the app has shared its data.
    let state: WidgetState?
    let size: WidgetSize
    let now: Date

    var body: some View {
        if let state {
            switch size {
            case .small: small(state)
            case .medium: medium(state)
            case .circular: circular(state)
            case .rectangular: rectangular(state)
            }
        } else {
            Text("Open BrushStreak to finish setting up.")
                .font(.rounded(14, .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(size == .small || size == .medium ? Color.white : Color.primary)
        }
    }

    // MARK: Home Screen

    private func small(_ state: WidgetState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                streak(state)
                Spacer()
                SkyMarker(routine: state.focus, size: 22)
            }
            Spacer(minLength: 6)
            headline(state, 30)
            Text(caption(state)).font(.rounded(13, .semibold)).opacity(0.9).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 6) {
                ForEach(DentalTask.allCases) { dot(state.marks[$0]) }
            }
            .padding(.top, 9)
        }
        .foregroundStyle(.white)
    }

    private func medium(_ state: WidgetState) -> some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 0) {
                streak(state)
                Spacer(minLength: 6)
                headline(state, 34)
                Text(caption(state)).font(.rounded(14, .semibold)).opacity(0.9).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(DentalTask.allCases) { task in
                    HStack(spacing: 8) {
                        dot(state.marks[task])
                        Text("\(task.routine.title) \(task.title.lowercased())").font(.rounded(14, .semibold))
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }

    private func streak(_ state: WidgetState) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill").foregroundStyle(Theme.sun)
            Text("\(state.streak.current)")
        }
        .font(.rounded(18, .bold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.streak.current)-day streak")
    }

    @ViewBuilder
    private func headline(_ state: WidgetState, _ points: CGFloat) -> some View {
        Group {
            switch state.state(of: state.focus) {
            case .open(let closes): countdown(to: closes)
            case .upcoming(let opens): Text(clockText(opens))
            case .asleep: Text("Rest up")
            case .done: Text(state.isPerfect ? "Perfect" : "Done")
            case .missed: Text("Closed")
            }
        }
        .font(.rounded(points, .bold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func countdown(to end: Date) -> some View {
        Text(timerInterval: min(now, end)...end, countsDown: true)
            .monospacedDigit()
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func caption(_ state: WidgetState) -> String {
        let routine = state.focus
        switch state.state(of: routine) {
        case .open: return "to " + state.remaining(routine).map { $0.title.lowercased() }.joined(separator: " and ")
        case .upcoming: return "\(routine.title) window opens"
        case .asleep: return "Starts when you wake"
        case .done: return state.isPerfect ? "All four in time" : "See you tomorrow"
        case .missed: return "\(routine.title) window"
        }
    }

    @ViewBuilder
    private func dot(_ mark: CompletionLog.Mark?) -> some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(mark == nil ? 0.6 : 1), lineWidth: 2)
            if mark == .onTime { Circle().fill(.white) }
            if let mark {
                Image(systemName: mark == .onTime ? "checkmark" : "clock.fill")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(mark == .onTime ? Color(hex: 0x14285A) : Color.white)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }

    // MARK: Lock Screen

    @ViewBuilder
    private func circular(_ state: WidgetState) -> some View {
        if case .open(let closes) = state.state(of: state.focus) {
            ProgressView(timerInterval: min(state.window(state.focus).opens, closes)...closes, countsDown: true) {
                EmptyView()
            } currentValueLabel: {
                Image(systemName: state.focus == .morning ? "sun.max.fill" : "moon.fill")
            }
            .progressViewStyle(.circular)
            .accessibilityLabel("\(state.focus.title) window open")
        } else {
            VStack(spacing: 0) {
                Image(systemName: "flame.fill").font(.system(size: 14))
                Text("\(state.streak.current)").font(.rounded(20, .bold))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(state.streak.current)-day streak")
        }
    }

    private func rectangular(_ state: WidgetState) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: state.focus == .morning ? "sun.max.fill" : "moon.fill")
                Text("\(state.focus.title) window")
            }
            .font(.rounded(14, .bold))
            headline(state, 20)
            Text(caption(state)).font(.rounded(13, .medium)).opacity(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
