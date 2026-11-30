import SwiftUI

extension Color {
    /// `#rrggbb`, the form the server and the web app name colours in.
    init(hex: String) {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255,
                  opacity: 1)
    }

    /// A-share colours: red is up, green is down. Each has the shade the web app uses for dark and light.
    static let rising = adaptive(dark: 0xF3687A, light: 0xBF294E)
    static let falling = adaptive(dark: 0x33D7A6, light: 0x087D60)
    static let accent = adaptive(dark: 0x2EE2B4, light: 0x087D61)
    static let violet = adaptive(dark: 0xBC9AFF, light: 0x734AB1)
    static let caution = adaptive(dark: 0xEEBC42, light: 0x9A6B00)
    static let card = adaptive(dark: 0x111D29, light: 0xFFFFFF)
    static let canvas = adaptive(dark: 0x0B131C, light: 0xF3F7FA)

    private static func adaptive(dark: UInt32, light: UInt32) -> Color {
        Color(UIColor { traits in UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light) })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

extension ShapeStyle where Self == Color {
    static var rising: Color { Color.rising }
    static var falling: Color { Color.falling }
    static var violet: Color { Color.violet }
    static var caution: Color { Color.caution }
}

/// The colour a price movement reads in; flat and unknown values stay neutral.
func tone(_ change: Double?) -> Color {
    guard let change else { return .secondary }
    return change > 0 ? .rising : change < 0 ? .falling : .secondary
}
