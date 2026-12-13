import SwiftUI

extension HandoffView {
    @ViewBuilder var actions: some View {
        let go = session.go
        let agent = session.agent.name
        switch session.page {
        case .nearby:
            pair("View ID", "Meet \(agent)", { go(.identity) }, { go(.intro) })
        case .intro:
            pair("View ID", "Add \(agent)", { go(.identity) }, { go(.drop) })
        case .identity:
            let known = session.identityBack == .drop
            pair("Back", known ? "Review task" : "Add \(agent)", session.leaveID, { go(known ? .packet : .drop) })
        case .drop:
            pair("View ID", "Review task", { go(.identity) }, { go(.packet) })
        case .packet:
            pair("Back", "Send to \(agent)", { go(.drop) }, { go(.receive) })
        case .receive:
            pair("Decline", "Accept & run", { go(.declined) }, { go(.track) }, danger: .left)
        case .track:
            pair("Revoke", session.working ? "Running checks…" : session.docs ? "View result" : "Take a call",
                 { go(.revoke) }, { if session.docs { session.runChecks() } else { go(.call) } }, danger: .left)
                .disabled(session.working)
        case .call:
            HStack {
                Spacer()
                callButton(session.working ? "Checking…" : "Use default", "phone.down.fill", .red, { session.runChecks() })
                Spacer()
                callButton("Answer", "phone.fill", .green, { go(.talk) })
                Spacer()
            }
        case .talk:
            pair("Use default", session.working ? "Running checks…" : "Send choice",
                 { session.banner = false; session.runChecks() }, { session.runChecks() })
                .disabled(session.working)
        case .results:
            pair("Activity", session.docs ? "Run fix in Docs" : "Try preview", { go(.audit) }, { go(.preview) })
        case .preview:
            if session.docs {
                pair("Back", "Run fix in Docs", session.leavePreview, { session.document = .fixed })
            } else {
                pair("Back", "Approve", session.leavePreview, { go(.approved) })
            }
        case .approved:
            pair("Activity", "Done", { go(.audit) }, { session.restart() })
        case .audit, .tamper:
            let copy = session.page == .tamper
            pair("Back", copy ? "Verify original" : "Alter a copy", session.leaveActivity, { go(copy ? .audit : .tamper) })
        case .revoke:
            pair("Cancel", "Revoke", { go(.track) }, { go(.stopped) }, danger: .right)
        case .stopped, .declined:
            pair("Activity", "Send again", { go(.audit) }, { go(.drop) })
        case .offline:
            pair("Activity", "Reconnect", { go(.audit) }, { go(.track) })
        case .find, .devices:
            EmptyView()
        }
    }

    private enum Danger { case neither, left, right }

    private func pair(_ left: String, _ right: String, _ primary: @escaping () -> Void,
                      _ secondary: @escaping () -> Void, danger: Danger = .neither) -> some View {
        HStack(spacing: 10) {
            Button(action: primary) {
                Text(left).foregroundStyle(danger == .left ? Palette.red : Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Palette.faint, in: Capsule())
            }
            Button(action: secondary) {
                Text(right).foregroundStyle(.white).padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(danger == .right ? LinearGradient(colors: [.red, Palette.red], startPoint: .top, endPoint: .bottom) : Palette.blueFill, in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
                    .shadow(color: Palette.shade, radius: 8, y: 4)
            }
        }
        .font(.headline).lineLimit(1).minimumScaleFactor(0.75)
    }

    private func callButton(_ label: String, _ symbol: String, _ tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.white)
                    .frame(width: 68, height: 68).background(tint.gradient, in: Circle())
                    .shadow(color: tint.opacity(0.27), radius: 10, y: 5)
                Text(label).font(.subheadline)
            }
        }
    }
}
