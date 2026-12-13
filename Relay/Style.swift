import SwiftUI

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.966 : 1)
            .animation(.easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            Palette.stage
            GeometryReader { geo in
                let r = max(geo.size.width, geo.size.height)
                RadialGradient(colors: [Palette.backA.opacity(0.75), .clear],
                               center: UnitPoint(x: 0.85, y: 0.05), startRadius: 0, endRadius: r * 0.6)
                RadialGradient(colors: [Palette.backB.opacity(0.8), .clear],
                               center: UnitPoint(x: 0.05, y: 0.85), startRadius: 0, endRadius: r * 0.6)
            }
        }
        .ignoresSafeArea()
    }
}

extension View {
    func glassCard(tint: Color? = nil) -> some View {
        self
            .background(Palette.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(tint?.opacity(0.35) ?? Palette.edge, lineWidth: 1)
            )
            .shadow(color: Palette.shade, radius: 18, y: 8)
    }
}

// MARK: - Palette (mirrors relay-prototype/relay.css light + dark tokens)

enum Palette {
    static let ink = Color(light: 0x111524, dark: 0xF4F6FF)
    static let soft = Color(light: 0x505970, dark: 0xB9C6DC)
    static let blue = Color(light: 0x075CC2, dark: 0x9BCCFF)
    static let red = Color(light: 0xB8253A, dark: 0xFF9BA2)
    static let green = Color(light: 0x127552, dark: 0x6CEAC0)
    static let bell = Color(light: 0x167FE9, dark: 0x75BBFF)
    static let stage = Color(light: 0xE8EEF9, dark: 0x0E1425)
    static let backA = Color(light: 0xBFEAFF, dark: 0x144468)
    static let backB = Color(light: 0xD4D0FF, dark: 0x37296B)
    static let glass = Color(light: 0xFFFFFF, lightAlpha: 0.73, dark: 0x222A40, darkAlpha: 0.81)
    static let edge = Color(light: 0xFFFFFF, lightAlpha: 0.64, dark: 0xFFFFFF, darkAlpha: 0.15)
    static let shade = Color(light: 0x1D3068, lightAlpha: 0.15, dark: 0x02061F, darkAlpha: 0.29)
    static let rule = Color(light: 0x1A2966, lightAlpha: 0.11, dark: 0xDDE6FF, darkAlpha: 0.15)
    static let faint = Color(light: 0x14204D, lightAlpha: 0.07, dark: 0xCEDAFF, darkAlpha: 0.09)
    static let keyword = Color(light: 0x8A2BB9, dark: 0xD7A6FF)
    static let string = Color(light: 0x127552, dark: 0x8FE3B4)
    static let blueFill = LinearGradient(colors: [Color(hex: 0x2A8CFF), Color(hex: 0x075CC2)],
                                         startPoint: .top, endPoint: .bottom)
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
