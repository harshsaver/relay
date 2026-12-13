import SwiftUI

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.966 : 1)
            .animation(.easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

/// Plain iOS grouped background, like Settings and Wallet.
struct Backdrop: View {
    var body: some View {
        Palette.stage.ignoresSafeArea()
    }
}

extension View {
    /// An inset grouped card: system secondary background, continuous corners, no glow.
    func glassCard(tint: Color? = nil) -> some View {
        self
            .background(Palette.glass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if let tint {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(tint.opacity(0.5), lineWidth: 1.5)
                }
            }
    }
}

// MARK: - Palette (iOS system colors, so the app matches the rest of iOS in light and dark)

enum Palette {
    static let ink = Color(uiColor: .label)
    static let soft = Color(uiColor: .secondaryLabel)
    static let blue = Color(uiColor: .systemBlue)
    static let red = Color(uiColor: .systemRed)
    static let green = Color(uiColor: .systemGreen)
    static let bell = Color(uiColor: .systemBlue)
    static let stage = Color(uiColor: .systemGroupedBackground)
    static let glass = Color(uiColor: .secondarySystemGroupedBackground)
    static let edge = Color(uiColor: .separator)
    static let shade = Color.black.opacity(0.06)
    static let rule = Color(uiColor: .separator)
    static let faint = Color(uiColor: .tertiarySystemFill)
    /// Xcode-style syntax colors for code samples.
    static let keyword = Color(uiColor: .systemPink)
    static let string = Color(uiColor: .systemRed)
    static let blueFill = LinearGradient(colors: [Color(uiColor: .systemBlue)], startPoint: .top, endPoint: .bottom)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    init(light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) {
        func ui(_ hex: UInt32, _ a: CGFloat) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: a)
        }
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark, darkAlpha) : ui(light, lightAlpha) })
    }
}
