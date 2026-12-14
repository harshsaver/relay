import SwiftUI

struct HandoffView: View {
    let session: RelaySession
    @State private var exportURL: URL?
    @State private var sharing = false
    @State private var orbFrame = CGRect.zero
    @State private var translation = CGSize.zero
    @State private var hovering = false
    @State private var showingEnvironment = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tapPeer) private var tapPeer
    private var page: RelayPage { session.page }
    private var docs: Bool { session.docs }
    private var go: (RelayPage) -> Void { session.go }
    private var agentName: String { session.agent.name }
    private var owner: String { session.agent.owner }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: geo.size.height < 525 ? 16 : 25) {
                        content(compact: geo.size.height < 525)
                    }
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDisabled(page == .drop && geo.size.height > 425)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
            actions
        }
        .coordinateSpace(name: "handoff")
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .sensoryFeedback(.impact(weight: .medium), trigger: hovering)
        .sheet(isPresented: $showingEnvironment) {
            if let env = session.agent.environment {
                EnvironmentSheet(environment: env, agent: session.agent, task: session.task)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $sharing) {
            if let exportURL { ActivitySheet(url: exportURL) }
        }
    }

    @ViewBuilder private func content(compact: Bool) -> some View {
        if let person = session.awaiting {
            Spacer(minLength: 0)
            StickPerson(id: person.lowercased(), name: person, height: compact ? 110 : 150, showsName: false)
            VStack(spacing: 10) {
                Text("Waiting for \(person)").font(.largeTitle.bold()).tracking(-1.1)
                Text("\(person)’s phone is asking them to accept \(session.name.lowercased()).")
                    .font(.body).foregroundStyle(Palette.soft).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                ProgressView().padding(.top, 8)
            }
            // Stage backup: long-press the waiting screen if the other phone's "accepted" never arrives.
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 0.8) {
                let docs = session.docs
                Task { await session.jumpNow(.track, docs: docs) }
            }
            Spacer(minLength: 0)
        } else {
            pageContent(compact: compact)
        }
    }

    @ViewBuilder private func pageContent(compact: Bool) -> some View {
        let hero: CGFloat = compact ? 88 : 128
        switch page {
        case .nearby, .intro:
            Spacer(minLength: 0)
            PersonWithAgent(agent: session.agent, height: compact ? 110 : 150)
            VStack(spacing: 10) {
                Text("\(owner) can help").font(.largeTitle.bold()).tracking(-1.1)
                Text("\(owner)’s AI helper can fix your task.\nNothing is shared until \(owner) says yes.")
                    .font(.body).foregroundStyle(Palette.soft).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
            Spacer(minLength: 0)
        case .identity:
            PersonWithAgent(agent: session.agent, height: compact ? 80 : 104)
            Tray("About \(agentName)") {
                detail("person.fill", "Belongs to", session.agent.ownerFullName)
                rule
                detail(session.selected.kind == .tablet ? "square" : session.selected.kind == .phone ? "iphone" : "laptopcomputer", "Lives on", session.device)
                rule
                detail("cpu", "Runs as", session.agent.runtime)
                if let env = session.agent.environment {
                    rule
                    Button { showingEnvironment = true } label: {
                        detail("square.stack.3d.up", "Factory Environment", "\(env.name) · \(env.status) ›", color: Palette.blue)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the Environment's details")
                }
                rule
                detail("eye", "Sees your files", "Only after \(owner) says yes")
                rule
                detail("lock.fill", "Publishes changes", "Never, you decide")
            }
        case .drop:
            agent(hero)
            Text("Send your task").font(.title2.bold())
            ticket
            if tapPeer != nil {
                caption("Touch phones to send it, or drag the card onto \(agentName).")
            } else {
                caption("Drag the card onto \(agentName), or just tap it.")
            }
        case .packet:
            Crown("Send to \(agentName)?", "\(session.task.source) · \(session.task.id)", diameter: hero * 0.72)
            Tray(session.name) {
                ForEach(session.items.indices, id: \.self) { i in
                    if i > 0 { rule }
                    detail(i == 2 ? "doc.text" : "chevron.left.forwardslash.chevron.right",
                           session.items[i].0, session.items[i].1)
                }
            }
            VStack(spacing: 10) {
                caption(session.isLive ? "Relay API · Vercel Board · \(session.liveSettings.recipient) accepts from their own session" : "One sandbox · 10 minutes · No secrets")
                if session.isLive, let message = session.liveMessage { caption(message) }
                Label("Signed with " + (session.run?.algorithm ?? "demo key"), systemImage: "checkmark.shield")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.green)
            }
        case .receive:
            Crown("Accept task?", "Harsh → \(agentName) · T-17", diameter: hero * 0.84)
            Tray("From Harsh") {
                Text(session.name).font(.title3.bold())
                Text(docs ? "\(agentName) can edit a copy of send.ts and rerun the check. Nothing is published." : "\(agentName) can edit a copy, run tests and return a preview. Only Harsh can ship.")
                    .font(.subheadline).foregroundStyle(Palette.soft).fixedSize(horizontal: false, vertical: true)
                if !session.task.scope.isEmpty {
                    rule
                    detail("scope", "Allowed", session.task.scope)
                }
                if let env = session.agent.environment {
                    rule
                    Button { showingEnvironment = true } label: {
                        detail("square.stack.3d.up", "Runs in", "\(env.name) ›", color: Palette.blue)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the Factory Environment's details")
                    detail("slider.horizontal.3", "Droid autonomy", env.autonomy)
                }
                rule
                HStack {
                    Label("Time left", systemImage: "timer")
                    Spacer()
                    if let deadline = session.deadline { Text(deadline, style: .timer).monospacedDigit().multilineTextAlignment(.trailing) }
                }.font(.subheadline.weight(.medium))
            }
            Label(TaskEnvelope.postQuantum ? "Post-quantum encrypted" : "Encrypted on this device", systemImage: "lock.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.green)
        case .track where session.isLive:
            liveTrack
        case .track:
            Trail(owner: owner)
            Tray("Find My Agent · T-17") {
                Text(docs ? "\(agentName) is checking line 3" : "\(agentName) is testing the fix").font(.title3.bold())
                Text(session.agent.environment.map { "Factory Environment · \($0.name) · fresh instance · Simulation" } ?? "Vercel Sandbox · sbx-17 · Simulation")
                    .font(.subheadline).foregroundStyle(Palette.soft)
                rule
                detail("checkmark.circle", "\(owner) accepted", "Access on", color: Palette.green)
                detail("lock", "Production access", "Off")
            }
            boardPlan(done: 0)
            HStack(spacing: 18) {
                if session.agent.environment != nil {
                    Button { showingEnvironment = true } label: {
                        Label("Environment", systemImage: "square.stack.3d.up")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 44).foregroundStyle(Palette.blue)
                    }
                }
                activity
            }
        case .call:
            Crown(agentName, "Incoming call · \(session.device)", diameter: hero)
            InfoCard("FaceTime for agents", "One quick decision", "Where should people see the team limit?", centered: true)
        case .talk:
            Crown(agentName, "Connected · Audio simulation", diameter: hero * 0.6)
            Waveform()
            Tray("Where should the limit appear?") {
                Text("“This team already has four members.”").font(.headline)
                rule
                placement(false, "Below the roster", "person.2")
                placement(true, "In a banner", "text.bubble")
            }
        case .results where session.isLive:
            liveResults(hero)
        case .results:
            Crown(docs ? "Fix ready" : "Checks passed", docs ? "Docs That Run · T-17" : "\(agentName) · Access ended", diameter: hero * 0.82)
            Tray(docs ? "send.ts · Line 3" : "Preview ready · T-17") {
                if docs { Text("Use the SDK’s text field").font(.headline) }
                ForEach(Array((session.report?.lines ?? []).enumerated()), id: \.offset) { i, line in
                    if i > 0 { rule }
                    detail(docs ? (line.passed ? "checkmark" : "minus") : "checkmark.circle", line.label, line.value,
                           color: line.passed ? Palette.green : Palette.red)
                }
                if !docs {
                    rule
                    detail("text.bubble", "Message", session.banner ? "Banner" : "Below roster")
                }
            }
            boardPlan(done: 2)
            caption("The preview is ready for Harsh.")
        case .preview:
            if docs {
                Crown("Preview ready", "send.ts · Line 3", diameter: hero * 0.83)
            } else {
                Crown("Team sign-up", "Preview · T-17", diameter: 0)
                teamPreview
                caption("Try adding a fifth person. Only the owner can approve the preview.")
            }
        case .approved where session.isLive:
            Crown("Approved", "By Harsh · T-17", diameter: hero)
            InfoCard("T-17 · Relay API", "Reviewed revision approved", liveApproval, centered: true)
        case .approved:
            Crown("Approved", "By Harsh · T-17", diameter: hero)
            InfoCard("T-17 · Local demo", "Preview approved", docs ? "You approved the example. Nothing was published." : "The checks and approval are recorded. Production is unchanged.", centered: true)
        case .audit, .tamper:
            auditContent(hero: hero)
        case .revoke:
            Crown("Stop \(agentName)?", "Vercel Sandbox · sbx-17", diameter: hero * 0.88)
            InfoCard("Revoke access", "Stop this run", "End \(agentName)’s permission to work on T-17. Keep your original files and test.")
        case .offline:
            Crown("Signal lost", "Last seen in Vercel Sandbox", diameter: hero, muted: true)
            InfoCard("Find My Agent", "Status unknown", "Reconnect to confirm the state of this run before issuing another grant.")
        case .stopped where session.isLive && session.liveSnapshot?.state == "stopping":
            Crown("Stopping \(session.agent.name)", "T-17 · Waiting for the server to confirm", diameter: hero, muted: true)
            InfoCard("Revoke access", "Stopping", "Relay is canceling the Board tasks and stopping the sandbox. Results that arrive now are discarded.")
        case .stopped, .declined:
            Crown(page == .declined ? "Task declined" : session.expired ? "Access expired" : "Access revoked",
                  "T-17 · No active grant", diameter: hero, muted: true)
            InfoCard("Work saved", page == .declined ? "\(owner) declined" : "Run stopped", "Your original files and failing test are still available on Harsh’s device.")
        case .find, .devices: EmptyView()
        }
    }

    /// The agent as a drop target for the task card.
    private func agent(_ size: CGFloat) -> some View {
        VStack(spacing: 8) {
            AgentAvatar(size: size * 0.85)
                .scaleEffect(hovering ? 1.16 : 1)
                .overlay { if hovering { Circle().strokeBorder(Palette.blue, style: .init(lineWidth: 2, dash: [5])).padding(-18) } }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("handoff")) } action: { orbFrame = $0 }
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, size * 0.31)
            Text(agentName).font(.largeTitle.bold()).tracking(-1.1)
                .lineLimit(1).minimumScaleFactor(0.7)
            caption("\(owner)’s AI helper")
        }
    }

    private var ticket: some View {
        HStack(spacing: 14) {
            Image(systemName: docs ? "doc.text" : "list.clipboard")
                .font(.title2).foregroundStyle(Palette.blue).frame(width: 48, height: 48)
                .background(Palette.faint, in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                Text(session.name).font(.headline)
                Text(docs ? "send.ts · Line 3 · 1 failing check" : "Board T-17 · 1 failing test").font(.footnote).foregroundStyle(Palette.soft)
            }
            Spacer(minLength: 0)
            Image(systemName: "circle.grid.2x2.fill").foregroundStyle(Palette.soft).font(.caption2)
        }
        .padding(18).glassCard(tint: hovering ? Palette.bell : nil)
        .scaleEffect(hovering ? 0.81 : translation == .zero ? 1 : 0.95)
        .offset(translation).zIndex(2)
        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .named("handoff"))
            .onChanged { value in
                translation = value.translation
                let inside = orbFrame.insetBy(dx: -38, dy: -38).contains(value.location)
                if hovering != inside { withAnimation(.snappy) { hovering = inside } }
            }.onEnded { value in
                let accept = orbFrame.insetBy(dx: -38, dy: -38).contains(value.location)
                withAnimation(.spring(duration: 0.32)) { translation = .zero; hovering = false }
                if accept { go(.packet) }
            })
        .onTapGesture { go(.packet) }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityAction { go(.packet) }
    }

    private var activity: some View {
        Button { go(.audit) } label: {
            Label("Signed activity", systemImage: "checkmark.shield")
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44).foregroundStyle(Palette.blue)
        }
    }

    @ViewBuilder private func auditContent(hero: CGFloat) -> some View {
        if let run = session.run {
            let ok = session.valid
            Crown(ok ? "Signatures valid" : "Change detected", run.algorithm + " · Local demo key", diameter: hero * 0.59, muted: !ok)
            Tray(ok ? "\(run.receipts.count) signed events" : "Altered copy · Rejected") {
                ForEach(Array(run.receipts.suffix(3)), id: \.entry.index) { item in
                    let altered = page == .tamper && item.entry.index == run.receipts.count - 1
                    detail(altered ? "xmark.shield" : "checkmark.shield", altered ? "Ship to production" : item.entry.action,
                           item.entry.actor, color: altered ? Palette.red : Palette.green)
                    rule
                }
                Text("Root · " + run.root.prefix(16) + "…").font(.caption.monospaced()).foregroundStyle(Palette.soft)
            }
            Button {
                do { exportURL = try run.export(); sharing = true }
                catch { session.error = "The original log couldn’t be exported." }
            } label: {
                Label("Export original log", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44).foregroundStyle(Palette.blue)
            }
        }
    }

    private var teamPreview: some View {
        Tray("Preview · Team sign-up") {
            if session.banner && session.blocked { warning }
            HStack(spacing: 10) {
                Spacer()
                ForEach(0..<4, id: \.self) { index in
                    Text(index < session.members ? ["H", "R", "J", "A"][index] : "")
                        .font(.headline).frame(width: 49, height: 49)
                        .background(index < session.members ? Palette.bell.opacity(0.18) : Palette.faint, in: Circle())
                }
                Spacer()
            }.padding(.top, 12)
            Text("\(session.members) of 4 members").font(.subheadline).frame(maxWidth: .infinity)
            if !session.banner && session.blocked { warning }
            HStack {
                Button { session.adjust(-1) } label: { Label("Remove", systemImage: "minus").frame(maxWidth: .infinity, minHeight: 44).bubble() }
                    .disabled(session.members == 0).opacity(session.members == 0 ? 0.5 : 1)
                Button { session.adjust(1) } label: { Label("Add", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44).bubble() }
            }.font(.subheadline.weight(.semibold)).foregroundStyle(Palette.blue)
        }.sensoryFeedback(.warning, trigger: session.blocked) { _, value in value }
    }

    private var warning: some View {
        Text("This team already has four members.").font(.footnote.weight(.medium)).foregroundStyle(Palette.red)
            .frame(maxWidth: .infinity).padding(8).background(Palette.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    private func placement(_ banner: Bool, _ text: String, _ icon: String) -> some View {
        Button { session.banner = banner } label: {
            HStack {
                Label(text, systemImage: icon)
                Spacer()
                if banner == session.banner { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.bell) }
            }
            .font(.subheadline.weight(.medium)).frame(minHeight: 44).padding(.horizontal, 12)
            .background(banner == session.banner ? Palette.bell.opacity(0.12) : Palette.faint, in: RoundedRectangle(cornerRadius: 14))
        }.accessibilityAddTraits(banner == session.banner ? .isSelected : [])
    }

    // MARK: Live mode

    private func short(_ digest: String?) -> String {
        guard let digest else { return "this revision" }
        return String(digest.replacingOccurrences(of: "sha256:", with: "").prefix(12))
    }

    private var liveHeadline: String {
        guard let snapshot = session.liveSnapshot else { return session.liveBusy ? "Sending to Relay…" : "Not sent yet" }
        switch snapshot.state {
        case "offered": return "Waiting for \(snapshot.recipient) to accept"
        case "accepted", "fixing": return "\(session.agent.name) is fixing line 3"
        case "reviewing": return "A second agent is checking the fix"
        case "awaiting_approval": return "Reviewed · ready for you"
        case "approving", "approved": return "Approved"
        case "rejected": return "The review rejected the fix"
        case "failed": return "The fix step failed"
        default: return snapshot.state.capitalized
        }
    }

    private var liveApproval: String {
        let task = session.liveSnapshot?.board.tasks?["approve"] ?? "?"
        return "Board task #\(task) records your decision for \(short(session.liveSnapshot?.approval?.digest)). Nothing was pushed, merged or deployed."
    }

    @ViewBuilder private var liveTrack: some View {
        let snapshot = session.liveSnapshot
        Trail()
        Tray("Relay API · T-17") {
            Text(liveHeadline).font(.title3.bold())
            Text(snapshot.map { "Board " + $0.taskIDs } ?? "Board · no tasks yet").font(.subheadline.monospaced()).foregroundStyle(Palette.soft)
            rule
            detail("person.crop.circle.badge.checkmark", "Recipient", snapshot.map { "\($0.agent) · \($0.recipient)" } ?? "—")
            detail("arrow.triangle.branch", "Step", snapshot?.step.capitalized ?? "Offer")
            if let reason = snapshot?.result?.reason ?? snapshot?.failure {
                detail("xmark.octagon", "Why", reason, color: Palette.red)
            }
            if let deadline = snapshot?.deadline, deadline > Date() {
                HStack {
                    Label("Time left", systemImage: "timer")
                    Spacer()
                    Text(deadline, style: .timer).monospacedDigit().multilineTextAlignment(.trailing)
                }.font(.subheadline.weight(.medium))
            }
        }
        if let message = session.liveMessage { caption(message) }
        if let transport = snapshot?.transport { Text(transport).font(.caption).foregroundStyle(Palette.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
        activity
    }

    @ViewBuilder private func liveResults(_ hero: CGFloat) -> some View {
        let result = session.liveSnapshot?.result
        Crown("Fix reviewed", "Independent review · \(short(result?.reviewedDigest))", diameter: hero * 0.82)
        Tray("\(result?.path ?? "send.ts") · Line \(result?.line ?? 3)") {
            ForEach(Array((result?.checks.review ?? []).enumerated()), id: \.offset) { index, check in
                if index > 0 { rule }
                detail(check.ok ? "checkmark" : "xmark", check.name.replacingOccurrences(of: "_", with: " "), check.ok ? "Passed" : "Failed",
                       color: check.ok ? Palette.green : Palette.red)
            }
        }
        caption("Run the reviewed revision in Docs, then approve it. Approval doesn’t publish anything.")
    }

    private var rule: some View { Divider().overlay(Palette.rule) }

    /// The handoff's plan on Vercel Board: one task per step, each claimed by its own worker profile.
    /// `done` is how many steps have completed; the next one is claimed, or held for the owner at approval.
    private func boardPlan(done: Int) -> some View {
        Tray("Vercel Board · #\(session.task.channel) · \(session.task.id)") {
            ForEach(Array(session.task.plan.enumerated()), id: \.offset) { i, step in
                if i > 0 { rule }
                let state = i < done ? "Completed"
                    : i == done ? (step.key == "approve" ? "Blocked · awaiting Harsh" : "Claimed by \(step.profile)")
                    : "Waiting on \(session.task.plan[i - 1].key)"
                detail(i < done ? "checkmark.circle.fill" : i == done ? "circle.dotted.circle" : "circle",
                       step.summary, state, color: i < done ? Palette.green : i == done ? Palette.blue : Palette.soft)
            }
        }
    }
    private func detail(_ symbol: String, _ label: String, _ value: String, color: Color = Palette.soft) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(Palette.soft).frame(width: 18)
            Text(label)
            Spacer(minLength: 4)
            Text(value).foregroundStyle(color).multilineTextAlignment(.trailing)
        }.font(.subheadline.weight(.medium)).frame(minHeight: 30)
    }
    private func caption(_ label: String) -> some View {
        Text(label).font(.subheadline).foregroundStyle(Palette.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
