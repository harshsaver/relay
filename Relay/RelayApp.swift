import SwiftUI

@main
struct RelayApp: App {
    var body: some Scene {
        WindowGroup { RelayRoot() }
    }
}

private struct RelayRoot: View {
    @State private var session = RelaySession()
    @State private var appearance: ColorScheme?
    @State private var showDocsAfterMenu = false
    @State private var tap = TapLink()
    /// True while the app fast-forwards the demo to match the other phone (hides the in-between screens).
    @State private var transitioning = false
    @State private var handoffDocs = false
    @AppStorage("relay.owner") private var owner = "Harsh"
    @AppStorage("relay.stage") private var stage = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .top) {
            if session.page.map {
                DiscoveryView(found: session.page == .devices, docs: session.docs,
                              discover: { session.discover() }, back: { session.go(.find) },
                              select: session.select,
                              devices: session.devices, searching: session.searching)
            } else {
                Backdrop()
                HandoffView(session: session)
                    .environment(\.agentLogo, session.agent.logo)
                    .environment(\.tapPeer, bannerVisible ? tap.peerName : nil)
                    .id(session.page)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                    .padding(.top, bannerVisible ? 140 : 60)
            }
            header
            TapPill(link: tap, visible: bannerVisible).padding(.top, 60)
        }
        .overlay {
            if transitioning {
                ZStack { Backdrop(); ProgressView().controlSize(.large) }
                    .transition(.opacity)
            }
        }
        .overlay {
            if let event = tap.event {
                TapHandoffEffect(event: event, done: {
                    // Sender: wait on a calm screen until the other phone accepts.
                    handoffDocs = event.docs
                    session.awaiting = event.peer
                    tap.dismiss()
                }, review: {
                    // Receiver: go straight to "Accept task?" with the same task, then reveal it.
                    handoffDocs = event.docs
                    transition { await session.jumpNow(.receive, docs: event.docs) }
                    tap.dismiss()
                }, notNow: {
                    tap.report("declined")
                    tap.endHandoff()
                    tap.dismiss()
                })
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .onChange(of: tap.remoteStep) { _, step in
            // Sender follows the receiver: accepted → tracking, results → review the fix, declined → declined.
            guard tap.activeRole == .sending, let step else { return }
            switch step.step {
            case "accepted": transition { await session.jumpNow(.track, docs: handoffDocs) }
            case "results": transition { await session.jumpNow(.results, docs: handoffDocs) }
            case "declined": transition { await session.jumpNow(.declined, docs: handoffDocs) }
            default: break
            }
        }
        .animation(.smooth(duration: 0.25), value: tap.event)
        .animation(.smooth(duration: 0.3), value: tap.peerName)
        .onAppear { tap.owner = owner; tap.stage = stage; tap.start(); syncTap() }
        .onChange(of: stage) { _, value in tap.stage = value }
        .onChange(of: bannerVisible, initial: true) { _, value in tap.armed = value }
        .onChange(of: owner) { _, value in tap.owner = value }
        .onChange(of: session.page) { _, page in
            syncTap()
            guard !transitioning else { return }
            if page == .find { tap.endHandoff(); return } // started over
            if tap.activeRole == .receiving {
                switch page {
                case .track: tap.report("accepted")
                case .results: tap.report("results")
                case .declined: tap.report("declined")
                default: break
                }
            }
        }
        .onChange(of: session.document) { _, _ in syncTap() }
        .onChange(of: tap.event) { _, event in
            if event != nil { session.document = nil; session.menu = false }
        }
        .foregroundStyle(Palette.ink)
        .tint(Palette.blue)
        .buttonStyle(PressStyle())
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.3), value: session.page)
        .sensoryFeedback(trigger: session.page) { _, page in
            switch page {
            case .receive, .approved, .results: return .success
            case .tamper, .declined, .stopped: return .warning
            default: return .selection
            }
        }
        .preferredColorScheme(appearance)
        .sheet(isPresented: $session.menu, onDismiss: {
            if showDocsAfterMenu { showDocsAfterMenu = false; session.document = .example }
        }) {
            ScenePicker(session: session, appearance: $appearance, owner: $owner, stage: $stage) {
                showDocsAfterMenu = true
                session.menu = false
            }
            .presentationDragIndicator(.visible)
            .preferredColorScheme(appearance)
        }
        .fullScreenCover(item: $session.document) { doc in
            DocsView(fixed: doc == .fixed, handOff: { session.restart(withDocs: true) }, reset: {
                if doc == .fixed { session.leavePreview(); session.document = .example }
            }, close: {
                if doc == .fixed { session.leavePreview() } else { session.document = nil }
            }, approve: { session.go(.approved) }, live: session.isLive ? session.liveSnapshot?.result : nil)
            .preferredColorScheme(appearance)
        }
        .alert("Handoff paused", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("Restart") { session.restart() }
        } message: { Text(session.error ?? "") }
        .task(id: session.deadline) {
            guard let deadline = session.deadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                session.expireIfNeeded()
            } catch { return }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            session.expireIfNeeded()
            tap.resume()
            Task { await session.refreshLive() }
        }
        // After a relaunch, pick the live handoff up again by its ID.
        .task { await session.resumeLive(onlyUnfinished: true) }
        // Polling is enough: the server's snapshot drives each step until the handoff finishes.
        .task(id: session.livePollKey) {
            guard session.livePollKey != nil else { return }
            while !Task.isCancelled {
                await session.refreshLive()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// The phone "holds" a task while the user is on a sending screen or the Docs page.
    private func syncTap() {
        tap.holding = [.nearby, .intro, .identity, .drop, .packet].contains(session.page) || session.document == .example
        tap.title = session.name
        tap.docs = session.docs || session.document == .example
    }

    /// The big "touch phones" banner only shows where it's useful: while holding a task to send,
    /// or on the map ready to receive, and never once a handoff is under way.
    private var bannerVisible: Bool {
        tap.peerName != nil && tap.activeRole == nil && session.awaiting == nil && !transitioning
            && (tap.holding || session.page.map)
    }

    private func transition(_ work: @escaping () async -> Void) {
        transitioning = true
        Task {
            await work()
            transitioning = false
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Button {
                session.restart()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(Palette.bell)
                    Text("Relay").tracking(-0.6)
                }
                .font(.system(size: 21, weight: .bold))
                .padding(.horizontal, session.page.map ? 13 : 2)
                .frame(height: 44)
                .bubble(enabled: session.page.map)
            }
            .accessibilityLabel("Restart Relay")
            Spacer(minLength: 2)
            if session.page.map {
                Button { session.document = .example } label: {
                    Label("Docs", systemImage: "doc.text").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 44).bubble()
                }
                .accessibilityLabel("Docs That Run")
            } else if session.page == .nearby {
                Button { session.go(.devices) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: session.selected.kind == .tablet ? "square" : session.selected.kind == .phone ? "iphone" : "laptopcomputer")
                        Text(session.device).lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(height: 44).bubble()
                }
            } else if session.page == .receive {
                Label(session.device, systemImage: "laptopcomputer").font(.footnote.weight(.medium))
            }
            Button { session.menu = true } label: {
                Image(systemName: "ellipsis").font(.headline.bold()).frame(width: 44, height: 44).bubble()
            }
            .accessibilityLabel("Demo controls")
        }
        .frame(height: 48)
        .padding(.horizontal, 18)
        .padding(.top, 6)
    }
}

extension View {
    @ViewBuilder func bubble(enabled: Bool = true) -> some View {
        if !enabled { self }
        else if #available(iOS 26.0, *) { self.glassEffect(.regular.interactive(), in: .capsule) }
        else { self.background(.regularMaterial, in: Capsule()).overlay(Capsule().strokeBorder(Palette.edge)) }
    }
}

private struct ScenePicker: View {
    let session: RelaySession
    @Binding var appearance: ColorScheme?
    @Binding var owner: String
    @Binding var stage: Bool
    let openDocs: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Offline demo · Nearby devices, calls and sandbox runs are simulated. Choosing a screen starts a new offline handoff.")
                        .font(.subheadline).foregroundStyle(Palette.soft)
                    LiveControls(session: session) {
                        session.menu = false
                        Task { await session.resumeLive() }
                    }
                    HStack(spacing: 10) {
                        Button(action: openDocs) {
                            Label("Docs That Run", systemImage: "doc.text")
                                .frame(maxWidth: .infinity, minHeight: 47).bubble()
                        }
                        Button { appearance = scheme == .dark ? .light : .dark } label: {
                            Image(systemName: scheme == .dark ? "sun.max" : "moon")
                                .frame(width: 47, height: 47).bubble()
                        }.accessibilityLabel("Switch appearance")
                        Button { session.restart() } label: {
                            Image(systemName: "arrow.counterclockwise").frame(width: 47, height: 47).bubble()
                        }.accessibilityLabel("Restart")
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.blue)
                    NavigationLink {
                        EnterpriseView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "building.2.fill").foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Palette.blue, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            Text("Enterprise").font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.soft)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 52)
                        .background(Palette.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .accessibilityLabel("Enterprise")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("This phone belongs to").font(.footnote.weight(.semibold)).foregroundStyle(Palette.soft)
                        Picker("This phone belongs to", selection: $owner) {
                            ForEach(["Harsh", "Rich", "Jeff"], id: \.self) { Text($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Toggle(isOn: $stage) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Stage mode").font(.body.weight(.semibold))
                            Text("Always show the other phone as nearby. A bump or long-press on the banner hands off, even without a connection.")
                                .font(.footnote).foregroundStyle(Palette.soft)
                        }
                    }
                    .padding(14)
                    .background(Palette.glass, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 9) {
                        ForEach(Array(RelayPage.allCases.enumerated()), id: \.offset) { index, page in
                            Button { session.jump(page) } label: {
                                HStack(spacing: 7) {
                                    Text(String(format: "%02d", index + 1)).font(.caption2.monospacedDigit()).foregroundStyle(Palette.blue)
                                    Text(page.rawValue).font(.footnote.weight(.semibold)).multilineTextAlignment(.leading)
                                }
                                .padding(.horizontal, 10)
                                .frame(maxWidth: .infinity, minHeight: 49, alignment: .leading)
                                .background(Palette.faint, in: RoundedRectangle(cornerRadius: 15))
                                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(page == session.page ? Palette.bell : .clear, lineWidth: 2))
                            }.accessibilityLabel(page.rawValue)
                        }
                    }
                }.padding(18)
            }
            .background(Backdrop())
            .navigationTitle("Relay")
            .toolbar { Button("Done") { session.menu = false } }
        }.buttonStyle(PressStyle())
    }
}

/// Live mode: Docs → Run → Hand Off sends T-17 to a Relay server. The offline demo stays one switch away.
private struct LiveControls: View {
    let session: RelaySession
    let resume: () -> Void
    @State private var settings = LiveSettings.load()
    @State private var token = LiveSecrets.token

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $settings.enabled) {
                Label("Live handoff", systemImage: "antenna.radiowaves.left.and.right").font(.subheadline.weight(.semibold))
            }
            if settings.enabled {
                TextField("https://relay.example.com", text: $settings.server)
                    .keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Session token", text: $token)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Recipient", text: $settings.recipient)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Text(settings.url == nil
                     ? "Use an https:// address, or http://localhost in the Simulator."
                     : "Docs → Run → Hand Off signs T-17 on this phone and sends it to this server. \(settings.recipient) accepts from their own session.")
                    .font(.footnote).foregroundStyle(Palette.soft)
                if let id = session.liveHandoffID {
                    Button(action: resume) {
                        Label("Resume " + id, systemImage: "arrow.clockwise").lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.blue)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .background(Palette.faint, in: RoundedRectangle(cornerRadius: 15))
        .onChange(of: settings) { _, value in session.saveLive(value) }
        .onChange(of: token) { _, value in LiveSecrets.token = value.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
