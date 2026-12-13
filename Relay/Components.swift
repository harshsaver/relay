import SwiftUI

struct Crown: View {
    let title: String
    let subtitle: String
    let diameter: CGFloat
    let muted: Bool

    init(_ title: String, _ subtitle: String, diameter: CGFloat, muted: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.diameter = diameter
        self.muted = muted
    }

    var body: some View {
        VStack(spacing: 7) {
            if diameter > 0 {
                AgentAvatar(size: diameter, muted: muted)
                    .padding(.vertical, min(46, diameter * 0.4)).accessibilityHidden(true)
            }
            Text(title).font(.largeTitle.bold()).tracking(-1.15)
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(subtitle).font(.subheadline).foregroundStyle(Palette.soft)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

struct Tray<Content: View>: View {
    let label: String
    let content: Content
    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Palette.blue)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(19).glassCard()
    }
}

struct InfoCard: View {
    let label: String
    let title: String
    let bodyText: String
    let centered: Bool

    init(_ label: String, _ title: String, _ body: String, centered: Bool = false) {
        self.label = label
        self.title = title
        bodyText = body
        self.centered = centered
    }

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: 8) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Palette.blue)
            Text(title).font(.title3.bold()).tracking(-0.4)
            Text(bodyText).font(.subheadline).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(20).glassCard()
    }
}

struct Trail: View {
    var owner = "Rich"
    var body: some View {
        HStack(spacing: 0) {
            station("iphone", name: "Harsh")
            connector
            station("checkmark.circle.fill", name: owner)
            connector
            AgentAvatar(size: 64).frame(height: 72).overlay(alignment: .bottom) { marker("Sandbox") }
        }
        .padding(.horizontal, 12).padding(.top, 36).padding(.bottom, 57)
    }

    private var connector: some View {
        GeometryReader { proxy in
            Path { path in
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: proxy.size.width, y: 0))
            }.stroke(Palette.bell.opacity(0.54), style: .init(lineWidth: 2, dash: [4, 5]))
        }.frame(height: 1)
    }

    private func station(_ icon: String, name: String) -> some View {
        Image(systemName: icon).font(.title2).foregroundStyle(Palette.bell)
            .frame(width: 54, height: 54).background(Palette.glass, in: Circle())
            .frame(height: 72).overlay(alignment: .bottom) { marker(name) }
    }

    private func marker(_ name: String) -> some View {
        Text(name).font(.footnote.weight(.medium)).fixedSize().foregroundStyle(Palette.soft).offset(y: 28)
    }
}

struct Waveform: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduced)) { time in
            let t = reduced ? 0.0 : time.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<28, id: \.self) { index in
                    let envelope = sin(.pi * Double(index) / 28)
                    let level = abs(sin(Double(index) * 2.41 + t * 4))
                    Capsule().frame(width: 3, height: 4 + 34 * envelope * level)
                }
            }.foregroundStyle(Palette.bell)
        }.frame(height: 40).accessibilityHidden(true)
    }
}
