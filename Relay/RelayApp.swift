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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack(alignment: .top) {
            if session.page.map {
                DiscoveryView(found: session.page == .devices, docs: session.docs,
                              discover: { session.go(.devices) }, back: { session.go(.find) },
                              select: session.select)
            } else {
                Backdrop()
                HandoffView(session: session)
                    .id(session.page)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                    .padding(.top, 60)
            }
            header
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
            ScenePicker(session: session, appearance: $appearance) {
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
                        Image(systemName: session.device.contains("Muse") ? "square" : "laptopcomputer")
                        Text(session.device).lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(height: 44).bubble()
                }
            } else if session.page == .receive {
                Label("Rich’s Mac", systemImage: "laptopcomputer").font(.footnote.weight(.medium))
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
