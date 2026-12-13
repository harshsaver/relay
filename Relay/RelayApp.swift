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
    @AppStorage("relay.owner") private var owner = "Harsh"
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
                    .environment(\.tapPeer, tap.peerName)
                    .id(session.page)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                    .padding(.top, tap.peerName == nil ? 60 : 140)
            }
            header
            TapPill(link: tap).padding(.top, 60)
        }
        .overlay {
            if let event = tap.event {
                TapHandoffEffect(event: event, done: { tap.dismiss() }, review: {
                    tap.dismiss()
                    session.jump(.receive)
                })
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .animation(.smooth(duration: 0.25), value: tap.event)
        .animation(.smooth(duration: 0.3), value: tap.peerName)
        .onAppear { tap.owner = owner; tap.start(); syncTap() }
        .onChange(of: owner) { _, value in tap.owner = value }
        .onChange(of: session.page) { _, _ in syncTap() }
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
            ScenePicker(session: session, appearance: $appearance, owner: $owner) {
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
            }, approve: { session.go(.approved) })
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
        .onChange(of: scenePhase) { _, phase in if phase == .active { session.expireIfNeeded(); tap.resume() } }
    }

    /// The phone "holds" a task while the user is on a sending screen or the Docs page.
    private func syncTap() {
        tap.holding = [.nearby, .intro, .identity, .drop, .packet].contains(session.page) || session.document == .example
        tap.title = session.name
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
    let openDocs: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Offline demo · Nearby devices, calls and sandbox runs are simulated. Choosing a screen starts a new handoff.")
                        .font(.subheadline).foregroundStyle(Palette.soft)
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
