import SwiftUI

extension HandoffView {
    @ViewBuilder var actions: some View {
        let go = session.go
        switch session.page {
        case .nearby:
            pair("View ID", "Meet Nova", { go(.identity) }, { go(.intro) })
        case .intro:
            pair("View ID", "Add Nova", { go(.identity) }, { go(.drop) })
        case .identity:
            let known = session.identityBack == .drop
            pair("Back", known ? "Review task" : "Add Nova", session.leaveID, { go(known ? .packet : .drop) })
        case .drop:
            pair("View ID", "Review task", { go(.identity) }, { go(.packet) })
        case .packet:
            pair("Back", "Send to Nova", { go(.drop) }, { go(.receive) })
        case .receive:
            pair("Decline", "Accept & run", { go(.declined) }, { go(.track) }, danger: .left)
        case .track:
            if session.isLive {
                let state = session.liveSnapshot?.state
                if state == "rejected" || state == "failed" {
                    pair("Activity", "Send again", { go(.audit) }, { go(.drop) })
                } else {
                    pair("Revoke", session.liveSnapshot?.reviewed == true ? "View result" : "Waiting…",
                         { go(.revoke) }, { go(.results) }, danger: .left)
                }
            } else {
                pair("Revoke", session.docs ? "View result" : "Take a call", { go(.revoke) }, { go(session.docs ? .results : .call) }, danger: .left)
            }
        case .call:
            HStack {
                Spacer()
                callButton("Use default", "phone.down.fill", .red, { go(.results) })
                Spacer()
                callButton("Answer", "phone.fill", .green, { go(.talk) })
                Spacer()
            }
        case .talk:
            pair("Use default", "Send choice", { session.banner = false; go(.results) }, { go(.results) })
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
