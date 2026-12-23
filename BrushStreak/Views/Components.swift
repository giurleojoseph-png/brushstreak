import SwiftUI
import UIKit

extension View {
    func card(_ padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

/// Shrinks a little while pressed.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
                Text(title)
            }
            .font(.rounded(18, .bold))
            .foregroundStyle(Theme.onMint)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.mint, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct StreakBadge: View {
    let streak: StreakSummary

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "flame.fill")
                .foregroundStyle(streak.current > 0 ? Theme.flame : Theme.secondary)
            Text("\(streak.current)")
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
                .monospacedDigit()
        }
        .font(.rounded(20, .bold))
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.card, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(streak.current)-day streak")
    }
}

/// Small sparkles for a perfect day. They fall once and disappear.
struct Celebration: View {
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Piece {
        var x, delay, speed, drift, spin, size: Double
        var color: Color
    }

    private static let pieces: [Piece] = {
        var random = SystemRandomNumberGenerator()
        let colors = [Theme.sun, Theme.mint, Color.white, Theme.flame]
        return (0..<70).map { index in
            Piece(x: .random(in: 0...1, using: &random), delay: .random(in: 0...0.5, using: &random),
                  speed: .random(in: 0.55...1, using: &random), drift: .random(in: -40...40, using: &random),
                  spin: .random(in: -6...6, using: &random), size: .random(in: 6...12, using: &random),
                  color: colors[index % colors.count])
        }
    }()

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    let time = timeline.date.timeIntervalSince(start)
                    for piece in Self.pieces {
                        let age = time - piece.delay
                        guard age > 0 else { continue }
                        let y = -20 + age * piece.speed * size.height * 0.6
                        let fade = max(0, min(1, 2.6 - age))
                        guard y < size.height + 20, fade > 0 else { continue }
                        var copy = context
                        copy.opacity = fade
                        copy.translateBy(x: piece.x * size.width + sin(age * 3) * piece.drift, y: y)
                        copy.rotate(by: .radians(age * piece.spin))
                        let box = CGRect(x: -piece.size / 2, y: -piece.size / 4, width: piece.size, height: piece.size / 2)
                        copy.fill(Path(roundedRect: box, cornerRadius: 2), with: .color(piece.color))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Shown only while reminders cannot work.
struct ReminderNotice: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch model.reminderStatus.authorization {
        case .notDetermined:
            notice("Reminders are off", "Allow notifications so BrushStreak can remind you.", "Turn on") {
                Task { await model.enableReminders() }
            }
        case .denied:
            notice("Reminders are blocked", "Turn on notifications for BrushStreak in iPhone Settings.", "Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        default:
            EmptyView()
        }
    }

    private func notice(_ title: String, _ text: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.slash.fill")
                .font(.title3)
                .foregroundStyle(Theme.alert)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(16, .bold)).foregroundStyle(Theme.ink)
                Text(text).font(.footnote).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
            Button(button, action: action)
                .font(.rounded(15, .bold))
                .foregroundStyle(Theme.mint)
        }
        .card(16)
    }
}
