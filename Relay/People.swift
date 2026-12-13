import SwiftUI
import UIKit

/// A person drawn as a stick figure. Uses the asset `stick-<id>` (e.g. `stick-rich`)
/// when the artwork is in Assets.xcassets, otherwise draws a native fallback.
struct StickPerson: View {
    let id: String
    let name: String
    var height: CGFloat = 120
    var waving = false
    var showsName = true

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let art = UIImage(named: "stick-\(id)\(waving ? "-wave" : "")") ?? UIImage(named: "stick-\(id)") {
                    Image(uiImage: art).resizable().scaledToFit()
                } else {
                    StickFigureShape(waving: waving)
                        .stroke(Palette.ink, style: StrokeStyle(lineWidth: max(2.5, height * 0.035), lineCap: .round, lineJoin: .round))
                        .aspectRatio(0.62, contentMode: .fit)
                }
            }
            .frame(height: height)
            if showsName { Text(name).font(.headline) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}

/// Simple stick figure in a 62×100 box.
private struct StickFigureShape: Shape {
    var waving: Bool

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x / 62 * w, y: rect.minY + y / 100 * h) }
        var path = Path()
        let r = 11 / 62 * w
        path.addEllipse(in: CGRect(x: p(31, 14).x - r, y: p(31, 14).y - r, width: r * 2, height: r * 2))
        path.move(to: p(31, 26)); path.addLine(to: p(31, 64))                 // body
        path.move(to: p(31, 64)); path.addLine(to: p(17, 96))                 // left leg
        path.move(to: p(31, 64)); path.addLine(to: p(45, 96))                 // right leg
        path.move(to: p(31, 38)); path.addLine(to: p(13, 56))                 // left arm
        path.move(to: p(31, 38))
        if waving { path.addLine(to: p(50, 26)); path.addLine(to: p(56, 12)) } // waving arm
        else { path.addLine(to: p(49, 56)) }
        return path
    }
}

/// A person next to their agent: makes "Rich’s agent" literal.
struct PersonWithAgent: View {
    let agent: AgentProfile
    var height: CGFloat = 120

    var body: some View {
        HStack(alignment: .bottom, spacing: 18) {
            StickPerson(id: agent.owner.lowercased(), name: agent.owner, height: height, waving: true)
            Image(systemName: "arrow.left.and.right")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.soft)
                .padding(.bottom, height * 0.45)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                AgentAvatar(size: height * 0.55, logo: agent.logo)
                    .frame(height: height, alignment: .center)
                Text(agent.name).font(.headline)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(agent.name)
        }
    }
}

/// The current agent's logo asset (e.g. "agent-rich"), set once at the screen root.
extension EnvironmentValues {
    @Entry var agentLogo: String = "agent-default"
    /// Name of the nearby Relay phone you can touch to hand off, if any (e.g. "Rich’s iPhone").
    @Entry var tapPeer: String? = nil
}

extension AgentProfile {
    var logo: String { "agent-\(owner.lowercased())" }
}

/// An agent's logo (Juno's orb artwork). Muted turns it grey for stopped or offline states.
struct AgentAvatar: View {
    let size: CGFloat
    var muted = false
    var logo: String? = nil
    @Environment(\.agentLogo) private var current

    var body: some View {
        let name = logo ?? current
        Image(UIImage(named: name) != nil ? name : "agent-default")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .saturation(muted ? 0 : 1)
            .opacity(muted ? 0.6 : 1)
            .accessibilityHidden(true)
    }
}
