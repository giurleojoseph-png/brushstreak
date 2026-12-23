import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

/// One palette for the app and the widgets.
enum Theme {
    static let background = Color(light: 0xE9EFF3, dark: 0x090F14)
    static let card = Color(light: 0xFFFFFF, dark: 0x141D25)
    static let ink = Color(light: 0x0F2330, dark: 0xF1F6F8)
    static let secondary = Color(light: 0x566A76, dark: 0x93A6B1)
    static let line = Color(light: 0xD5DFE5, dark: 0x26333D)
    static let mint = Color(light: 0x087A6B, dark: 0x4FE0C8)
    static let onMint = Color(light: 0xFFFFFF, dark: 0x05231E)
    static let flame = Color(light: 0xD9541A, dark: 0xFF9152)
    static let alert = Color(light: 0xB13A44, dark: 0xF2919A)

    /// Sunrise and night, dark enough for white text all the way down.
    static let morningSky = [Gradient.Stop(color: Color(hex: 0x103E78), location: 0), Gradient.Stop(color: Color(hex: 0x2F66B3), location: 0.42),
                             Gradient.Stop(color: Color(hex: 0x7560A9), location: 0.8), Gradient.Stop(color: Color(hex: 0xD07A68), location: 1)]
    static let nightSky = [Gradient.Stop(color: Color(hex: 0x070D24), location: 0), Gradient.Stop(color: Color(hex: 0x14285A), location: 0.5),
                           Gradient.Stop(color: Color(hex: 0x3A5BA6), location: 1)]
    static let sun = Color(hex: 0xFFD978)
    static let moon = Color(hex: 0xF3EDD2)

    static func sky(_ routine: Routine) -> LinearGradient {
        LinearGradient(stops: routine == .morning ? morningSky : nightSky, startPoint: .top, endPoint: .bottom)
    }

    static let cardRadius: CGFloat = 26
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// "4:12:33", or "42:10" under an hour.
func countdownText(_ seconds: TimeInterval) -> String {
    let whole = max(0, Int(seconds.rounded(.up)))
    let hours = whole / 3600, minutes = whole / 60 % 60, rest = whole % 60
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}

func clockText(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}
