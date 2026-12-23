import UIKit

@MainActor
enum Haptics {
    static let settingKey = "hapticsOn"

    private static var isOn: Bool {
        UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true
    }

    static func tap() {
        if isOn { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }

    /// Time to move to the next part of the mouth.
    static func section() {
        if isOn { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }

    static func success() {
        if isOn { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }
}
