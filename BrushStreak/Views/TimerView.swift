import Combine
import SwiftUI
import UIKit

struct TimerSession: Identifiable {
    let id = UUID()
    let routine: Routine
    /// Fixed when the timer opens, so finishing after the day turns over still counts for this day.
    let day: DayKey
}

/// All 32 teeth, seen as in a mirror. They light up one by one, starting at the upper right.
struct TeethView: View {
    /// 0…1 over the full two minutes.
    let progress: Double

    /// From the back molar to the front, relative widths.
    private static let half: [CGFloat] = [1.24, 1.26, 1.16, 0.94, 0.92, 0.96, 0.84, 1.02]
    private static let arch: [CGFloat] = half + half.reversed()

    var body: some View {
        Canvas { context, size in
            let total = Self.arch.reduce(0, +)
            let gap = size.height * 0.10
            let radiusX = size.width * 0.41, radiusY = (size.height - gap) * 0.41
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let unit = .pi * (radiusX + radiusY) / 2 / total * 0.9
            let lit = progress * 32
            let section = min(3, Int(progress * 4))

            for lower in [false, true] {
                var used: CGFloat = 0
                for (index, weight) in Self.arch.enumerated() {
                    let fraction = Double((used + weight / 2) / total)
                    used += weight
                    let angle = Double.pi * (lower ? 1 + fraction : fraction)
                    let x = center.x + radiusX * CGFloat(cos(angle))
                    let y = center.y + (lower ? gap / 2 : -gap / 2) - radiusY * CGFloat(sin(angle))
                    let normal = atan2(-sin(angle) / Double(radiusY), cos(angle) / Double(radiusX))

                    let number = index + (lower ? 16 : 0)
                    let amount = min(max(lit - Double(number), 0), 1)
                    let resting = number / 8 == section ? 0.34 : 0.16
                    var tooth = context
                    tooth.translateBy(x: x, y: y)
                    tooth.rotate(by: .radians(normal + .pi / 2))
                    let box = CGRect(x: -weight * unit / 2, y: -unit * 0.68, width: weight * unit, height: unit * 1.36)
                    tooth.fill(Path(roundedRect: box, cornerRadius: unit * 0.42),
                               with: .color(.white.opacity(resting + (1 - resting) * amount)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct TimerView: View {
    let session: TimerSession

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var timer = BrushTimer()
    @State private var now = Date()
    @State private var startedAt: Date?
    @State private var lastSection = 0

    private let ticker = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    private let sectionNames = ["Upper right", "Upper left", "Lower left", "Lower right"]

    private var isRunning: Bool {
        if case .running = timer.phase { return true }
        return false
    }

    var body: some View {
        let remaining = timer.remaining(at: now)
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.18), in: Circle())
                }
                .accessibilityLabel("Close")
                Spacer()
                Text("\(session.routine.title) brush").font(.rounded(18, .bold)).foregroundStyle(.white)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            Spacer(minLength: 12)
            ZStack {
                TeethView(progress: 1 - remaining / BrushTimer.duration)
                VStack(spacing: 2) {
                    Text(countdownText(remaining)).font(.rounded(62, .bold)).monospacedDigit()
                    Text(timer.phase == .finished ? "Logged" : sectionNames[timer.section(at: now)])
                        .font(.rounded(18, .semibold))
                        .contentTransition(.opacity)
                }
                .foregroundStyle(.white)
            }
            .frame(maxWidth: 360, maxHeight: 440)
            Spacer(minLength: 12)
            Text(hint)
                .font(.rounded(17, .medium))
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
                .frame(minHeight: 48)
            button.padding(.top, 14)
        }
        .padding(22)
        .background { SkyBackground(routine: session.routine).ignoresSafeArea() }
        .onReceive(ticker) { _ in update() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { update() }
        }
        .onChange(of: isRunning) { _, running in
            UIApplication.shared.isIdleTimerDisabled = running
        }
        .onAppear {
            #if DEBUG
            if let elapsed = Demo.timerElapsed {
                timer.start(at: Date().addingTimeInterval(-elapsed))
                now = Date()
            }
            #endif
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.notifications.cancelTimer()
        }
    }

    private var hint: String {
        switch timer.phase {
        case .idle: return "Your phone taps you every 30 seconds\nwhen it's time to switch."
        case .running: return "Small circles, along the gum line."
        case .paused: return "Paused. Pick up where you left off."
        case .finished: return "Nice brushing. Floss next."
        }
    }

    private var button: some View {
        Button(action: press) {
            Text(buttonTitle)
                .font(.rounded(19, .bold))
                .foregroundStyle(Color(hex: 0x0F2330))
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(.white, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }

    private var buttonTitle: String {
        switch timer.phase {
        case .idle: return "Start"
        case .running: return "Pause"
        case .paused: return "Resume"
        case .finished: return "Done"
        }
    }

    private func press() {
        switch timer.phase {
        case .idle, .paused: start()
        case .running: pause()
        case .finished: dismiss()
        }
    }

    private func start() {
        now = Date()
        if startedAt == nil { startedAt = now }
        timer.start(at: now)
        lastSection = timer.section(at: now)
        model.notifications.scheduleTimer(after: timer.remaining(at: now), routine: session.routine, day: session.day)
        Haptics.tap()
    }

    private func pause() {
        now = Date()
        timer.pause(at: now)
        model.notifications.cancelTimer()
        if timer.phase == .finished { finish() } else { Haptics.tap() }
    }

    private func update() {
        guard isRunning else { return }
        now = Date()
        if timer.tick(at: now) {
            finish()
            return
        }
        let section = timer.section(at: now)
        if section != lastSection {
            lastSection = section
            Haptics.section()
        }
    }

    private func finish() {
        model.notifications.cancelTimer()
        model.finishBrushing(session.routine, on: session.day, startedAt: startedAt ?? now)
        Haptics.success()
    }
}
