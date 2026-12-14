import SwiftUI
import UIKit
import CoreMotion
import MultipeerConnectivity
import AudioToolbox

// MARK: - TapLink
//
// Phone-to-phone "touch to hand off" for the demo, with no server and no internet:
// • MultipeerConnectivity links two nearby iPhones running Relay (Bluetooth / peer-to-peer Wi-Fi).
// • CoreMotion watches for the sharp knock of two phones touching.
// • When both phones feel a knock within `window` seconds of each other, both play the effect.
//   The phone holding a task sends; the other receives.

private func tapLog(_ message: String) { print("[RelayTap] \(message)") }

@Observable
final class TapLink: NSObject {
    enum Role: Equatable { case sending, receiving }
    struct Event: Identifiable, Equatable {
        let id = UUID()
        let role: Role
        /// The other person's name, e.g. "Rich".
        let peer: String
        let title: String
        let docs: Bool
    }

    /// A step the other phone reached after a handoff ("accepted", "results", "declined").
    struct RemoteStep: Equatable {
        let id = UUID()
        let step: String
    }

    /// The phone Multipeer is actually connected to, if any.
    private(set) var linkedName: String?
    /// Stage mode: always show the other demo phone as nearby, and let a bump on this phone fire the
    /// handoff by itself. A real connection still syncs both phones when there is one.
    var stage = false
    /// True while the nearby banner is on screen; stage mode only fires from a bump then.
    var armed = false
    var peerName: String? { linkedName ?? (stage ? "\(owner == "Rich" ? "Harsh" : "Rich")’s iPhone" : nil) }
    private(set) var event: Event?
    /// Set when a tap handoff happens; cleared when either phone starts over.
    private(set) var activeRole: Role?
    private(set) var remoteStep: RemoteStep?
    var owner = "Harsh" { didSet { if owner != oldValue { restart() } } }
    var holding = false { didSet { if holding != oldValue { sendState() } } }
    var title = "Fix the docs example" { didSet { if title != oldValue { sendState() } } }
    var docs = false { didSet { if docs != oldValue { sendState() } } }

    private static let service = "relay-tap"
    private let window: TimeInterval = 0.6
    private let threshold = 1.25 // g of user acceleration
    private let token = UUID().uuidString

    private var me: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private let motion = CMMotionManager()

    /// Peers seen by the browser, with their tie-break token, so we can re-invite without restarting browsing.
    private var discovered: [MCPeerID: String] = [:]
    /// Retired Multipeer objects are kept alive briefly: iOS finishes cancelling them asynchronously,
    /// and releasing them at once crashes inside CFNetwork (_BrowserCancel on a freed object).
    private var retired: [AnyObject] = []
    /// When we last invited each peer, so overlapping invitations don't cancel each other.
    private var invitedAt: [MCPeerID: Date] = [:]

    private var lastLocalBump: Date?
    private var lastPeerBump: Date?
    private var peerHolding = false
    private var peerTitle = ""
    private var peerDocs = false
    private var peerToken = ""

    // MARK: Lifecycle

    func start() {
        guard session == nil else { return }
        let me = MCPeerID(displayName: "\(owner)’s iPhone")
        let session = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        let advertiser = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["t": token, "o": owner], serviceType: Self.service)
        advertiser.delegate = self
        let browser = MCNearbyServiceBrowser(peer: me, serviceType: Self.service)
        browser.delegate = self
        (self.me, self.session, self.advertiser, self.browser) = (me, session, advertiser, browser)
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        tapLog("start owner=\(owner) token=\(token.prefix(8))")
        startMotion()
    }

    func stop() {
        advertiser?.delegate = nil
        browser?.delegate = nil
        session?.delegate = nil
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
        motion.stopDeviceMotionUpdates()
        let old: [AnyObject] = [advertiser, browser, session].compactMap { $0 }
        retired.append(contentsOf: old)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            self?.retired.removeAll { item in old.contains { $0 === item } }
        }
        (me, session, advertiser, browser) = (nil, nil, nil, nil)
        discovered = [:]
        invitedAt = [:]
        linkedName = nil
    }

    private func restart() { stop(); start() }

    /// The same phone reappearing with a new peer ID means its app relaunched; our "connected" peer is a ghost.
    /// Drop it now instead of waiting ~20s for Multipeer to time it out.
    private func dropStaleConnection(to peer: MCPeerID) {
        guard let session, !session.connectedPeers.isEmpty,
              session.connectedPeers.allSatisfy({ $0.displayName == peer.displayName && $0 != peer }) else { return }
        tapLog("stale connection to \(peer.displayName), resetting")
        linkedName = nil
        replaceSession()
    }

    private func replaceSession() {
        guard let me, let old = session else { return }
        old.delegate = nil
        old.disconnect()
        retired.append(old)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.retired.removeAll { $0 === old } }
        let fresh = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        fresh.delegate = self
        session = fresh
        invitedAt = [:]
        tapLog("fresh session")
    }

    /// iOS pauses Multipeer when the app leaves the foreground; nudge reconnection when it's back.
    func resume() {
        guard session != nil else { start(); return }
        inviteKnownPeers()
    }

    /// Invite every known peer we're responsible for inviting (lower token invites) that isn't connected.
    private func inviteKnownPeers() {
        guard let session, session.connectedPeers.isEmpty else { return } // demo pairs two phones
        for (peer, theirs) in discovered where token < theirs { invite(peer) }
    }

    private func invite(_ peer: MCPeerID) {
        guard let session, let browser, !session.connectedPeers.contains(peer) else { return }
        if let last = invitedAt[peer], Date().timeIntervalSince(last) < 7 { return } // one in flight
        invitedAt[peer] = Date()
        tapLog("inviting \(peer.displayName)")
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 6)
    }

    func dismiss() { event = nil }

    /// Tell the other phone how far this side of the handoff has got.
    func report(_ step: String) { send(["type": "step", "step": step]) }

    func endHandoff() { activeRole = nil; remoteStep = nil }

    /// Stage backup: long-press the status pill to fire the effect on both phones.
    func forceTap() {
        guard peerName != nil else { return }
        send(["type": "force"])
        fire(local: true)
    }

    // MARK: Motion

    private func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 100
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let a = data?.userAcceleration else { return }
            let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            guard g > self.threshold, self.event == nil else { return }
            let now = Date()
            if let last = self.lastLocalBump, now.timeIntervalSince(last) < 0.8 { return }
            self.lastLocalBump = now
            self.send(["type": "bump"])
            if self.stage && self.armed { self.fire(local: true); return }
            if let peer = self.lastPeerBump, abs(now.timeIntervalSince(peer)) < self.window { self.fire() }
        }
    }

    // MARK: Matching

    private func fire(local: Bool = false) {
        guard event == nil, let peer = peerName else { return }
        lastLocalBump = nil
        lastPeerBump = nil
        let sending: Bool
        if linkedName == nil {
            // Stage mode without a link: this phone decides alone. Holding a task means sending.
            sending = holding
            if !sending { (peerTitle, peerDocs) = ("Fix the docs example", true) }
        } else if holding != peerHolding { sending = holding }
        else { sending = token < peerToken } // tie-break, same answer on both phones
        let person = peer.components(separatedBy: "’").first ?? peer
        activeRole = sending ? .sending : .receiving
        remoteStep = nil
        event = Event(role: activeRole!, peer: person, title: sending ? title : peerTitle, docs: sending ? docs : peerDocs)
    }

    // MARK: Messages

    private func sendState() {
        send(["type": "state", "holding": holding ? "1" : "0", "title": title, "docs": docs ? "1" : "0", "t": token])
    }

    private func send(_ message: [String: String]) {
        guard let session, !session.connectedPeers.isEmpty,
              let data = try? JSONEncoder().encode(message) else { return }
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    private func receive(_ message: [String: String]) {
        switch message["type"] {
        case "state":
            peerHolding = message["holding"] == "1"
            peerTitle = message["title"] ?? ""
            peerDocs = message["docs"] == "1"
            peerToken = message["t"] ?? ""
        case "bump":
            let now = Date()
            lastPeerBump = now
            if let local = lastLocalBump, abs(now.timeIntervalSince(local)) < window { fire() }
        case "force":
            fire()
        case "step":
            if let step = message["step"], activeRole != nil { remoteStep = RemoteStep(step: step) }
        default: break
        }
    }
}

extension TapLink: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        tapLog("state \(peerID.displayName) -> \(state.rawValue)")
        DispatchQueue.main.async {
            guard session === self.session else { return } // late callback from a retired session
            switch state {
            case .connected:
                self.invitedAt[peerID] = nil
                self.linkedName = peerID.displayName
                self.sendState()
            case .notConnected:
                if self.linkedName == peerID.displayName { self.linkedName = nil }
                self.invitedAt[peerID] = nil
                // A Multipeer session that lost its peer often refuses to reconnect: swap in a fresh one,
                // then re-invite. Never stop/start browsing here (that crashed CFNetwork).
                if session.connectedPeers.isEmpty { self.replaceSession() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.inviteKnownPeers() }
            default: break
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let message = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        DispatchQueue.main.async {
            guard session === self.session else { return }
            self.receive(message)
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension TapLink: MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        tapLog("invited by \(peerID.displayName)")
        DispatchQueue.main.async {
            guard self.session != nil else { invitationHandler(false, nil); return }
            self.dropStaleConnection(to: peerID)
            guard let session = self.session else { invitationHandler(false, nil); return }
            invitationHandler(session.connectedPeers.isEmpty, session)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        tapLog("found \(peerID.displayName) info=\(info ?? [:])")
        DispatchQueue.main.async {
            // Only one side invites, so the pair never double-connects.
            guard let theirs = info?["t"] else { return }
            // A relaunched app comes back with a new peer ID under the same name: forget the stale one.
            for old in self.discovered.keys where old.displayName == peerID.displayName && old != peerID {
                self.discovered[old] = nil
                self.invitedAt[old] = nil
            }
            self.discovered[peerID] = theirs
            self.dropStaleConnection(to: peerID)
            guard self.token < theirs, self.session?.connectedPeers.isEmpty == true else { return }
            self.invite(peerID)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        tapLog("lost \(peerID.displayName)")
        DispatchQueue.main.async { self.discovered[peerID] = nil }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) { tapLog("browse failed \(error)") }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) { tapLog("advertise failed \(error)") }
}

// MARK: - Nearby banner

/// Large banner shown while another Relay phone is connected. Long-press is a stage backup for the tap.
struct TapPill: View {
    let link: TapLink
    var visible = true

    var body: some View {
        if visible, let peer = link.peerName {
            HStack(spacing: 14) {
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .symbolEffect(.variableColor.iterative, options: .repeating)
                    .frame(width: 50, height: 50)
                    .background(Palette.blue, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(peer) is nearby").font(.headline).foregroundStyle(Palette.ink)
                    Text(link.holding ? "Touch the tops of your phones to send" : "Touch the tops of your phones")
                        .font(.subheadline).foregroundStyle(Palette.soft)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Palette.glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.blue.opacity(0.5), lineWidth: 2))
            .shadow(color: .black.opacity(0.1), radius: 14, y: 6)
            .padding(.horizontal, 16)
            .onLongPressGesture(minimumDuration: 0.6) { link.forceTap() }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(peer) is nearby. Touch the tops of your phones to hand off.")
            .accessibilityAction(named: "Hand off now") { link.forceTap() }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

// MARK: - Effect

/// The full-screen handoff moment. Contact point is the top edge, where the phones touch.
struct TapHandoffEffect: View {
    let event: TapLink.Event
    let done: () -> Void
    let review: () -> Void
    let notNow: () -> Void

    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var sending: Bool { event.role == .sending }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            TimelineView(.animation(paused: reduceMotion)) { tl in
                let t = reduceMotion ? 3 : tl.date.timeIntervalSince(start)
                let settled = reduceMotion || t > (sending ? 0.8 : 1.3)
                ZStack {
                    Color.black.opacity(min(0.72, t * 2.4)).ignoresSafeArea()
                    if !reduceMotion {
                        Canvas { ctx, s in drawImpact(ctx, s, t) }
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                    card(t, size)
                    if settled { result.transition(.opacity) }
                }
                .animation(.easeOut(duration: 0.35), value: settled)
            }
        }
        .onAppear {
            start = Date()
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
            AudioServicesPlaySystemSound(sending ? 1001 : 1003)
            DispatchQueue.main.asyncAfter(deadline: .now() + (sending ? 0.55 : 1.05)) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        }
    }

    // Shockwave rings, top-edge flash and sparks, all from the contact point.
    private func drawImpact(_ ctx: GraphicsContext, _ s: CGSize, _ t: Double) {
        let origin = CGPoint(x: s.width / 2, y: 0)
        let reach = max(s.width, s.height) * 1.35

        // Edge flash where the phones touched.
        let flash = max(0, 1 - t / 0.45)
        if flash > 0 {
            let rect = CGRect(x: 0, y: 0, width: s.width, height: 160)
            ctx.fill(Path(rect), with: .linearGradient(
                Gradient(colors: [Color(hex: 0x9BE7FF).opacity(0.95 * flash), .clear]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: rect.height)))
            ctx.fill(Path(ellipseIn: CGRect(x: origin.x - 140, y: -90, width: 280, height: 180)),
                     with: .radialGradient(Gradient(colors: [.white.opacity(flash), .clear]),
                                           center: origin, startRadius: 0, endRadius: 140))
        }

        // Three shockwaves.
        for i in 0..<3 {
            let p = (t - Double(i) * 0.13) / 1.1
            guard p > 0, p < 1 else { continue }
            let eased = 1 - pow(1 - p, 3)
            let r = reach * eased
            let ring = Path(ellipseIn: CGRect(x: origin.x - r, y: origin.y - r, width: r * 2, height: r * 2))
            ctx.stroke(ring, with: .linearGradient(
                Gradient(colors: [Color(uiColor: .systemBlue), Color(uiColor: .systemCyan), .white]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: s.width, y: s.height)),
                       lineWidth: (1 - p) * 10 + 1)
        }

        // Sparks: burst downward from the contact point.
        var g = ctx
        g.addFilter(.blur(radius: 0.6))
        for i in 0..<56 {
            let seed = Double(i) * 12.9898
            let rand = { (k: Double) in (sin(seed * k) * 43758.5453).truncatingRemainder(dividingBy: 1).magnitude }
            let delay = rand(1.7) * 0.12
            let life = 0.7 + rand(2.3) * 0.6
            let p = (t - delay) / life
            guard p > 0, p < 1 else { continue }
            let angle = Double.pi * (0.08 + 0.84 * rand(3.1))   // downward fan
            let speed = (0.35 + rand(4.7) * 0.75) * Double(s.height)
            let d = speed * (1 - pow(1 - p, 2))
            let x = origin.x + cos(angle) * d
            let y = origin.y + sin(angle) * d + 120 * p * p
            let r = (1 - p) * (2 + rand(5.3) * 3)
            let hue = rand(6.1)
            let color = hue < 0.5 ? Color(uiColor: .systemCyan) : .white
            g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color.opacity(1 - p)))
        }
    }

    // The task card: flies out through the top (sending) or drops in from the top (receiving).
    @ViewBuilder private func card(_ t: Double, _ size: CGSize) -> some View {
        let offTop = -size.height * 0.62
        let (y, scale, blur, opacity): (Double, Double, Double, Double) = {
            if reduceMotion { return (0, 1, 0, sending ? 0 : 1) }
            if sending {
                let p = min(1, max(0, (t - 0.05) / 0.5))
                let e = p * p * p
                return (offTop * e, 1 - 0.55 * e, 10 * e, 1 - max(0, p - 0.85) / 0.15)
            } else {
                let p = min(1, max(0, (t - 0.25) / 0.75))
                let spring = 1 - pow(1 - p, 3) * cos(p * .pi * 1.6)
                return (offTop * (1 - spring), 0.6 + 0.4 * min(1, spring), 8 * (1 - p), min(1, p * 3))
            }
        }()
        // Motion trail
        ForEach(0..<3, id: \.self) { i in
            taskCard.opacity(opacity * (sending ? 0.18 : 0.14) * Double(3 - i) / 3)
                .scaleEffect(scale)
                .offset(y: y + (sending ? 1 : -1) * Double(i + 1) * 26 * (blur / 10))
                .blur(radius: blur + Double(i) * 4)
        }
        taskCard
            .scaleEffect(scale)
            .blur(radius: blur * 0.3)
            .offset(y: y)
            .opacity(opacity)
            .shadow(color: Color(uiColor: .systemBlue).opacity(0.45), radius: 30)
            .offset(y: sending ? 0 : -60)
    }

    private var taskCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "doc.text.fill")
                .font(.title2).foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Palette.blueFill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.headline).foregroundStyle(Palette.ink)
                Text("T-17 · 1 failing check").font(.footnote).foregroundStyle(Palette.soft)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 310)
        .glassCard()
    }

    /// The calm end state: who, what, and one clear next step.
    private var result: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack(alignment: .bottomTrailing) {
                StickPerson(id: event.peer.lowercased(), name: event.peer, height: 150, waving: !sending, showsName: false)
                Image(systemName: sending ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                    .font(.system(size: 40))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, sending ? Palette.green : Palette.blue)
                    .background(Circle().fill(Palette.stage).padding(-3))
                    .offset(x: 18, y: 4)
            }
            Text(sending ? "Sent to \(event.peer)" : "\(event.peer) sent you a task")
                .font(.largeTitle.bold()).multilineTextAlignment(.center)
                .padding(.top, 24)
            Text(sending ? "\(event.peer) will decide if their agent takes it." : "Nothing happens until you say yes.")
                .font(.body).foregroundStyle(Palette.soft).multilineTextAlignment(.center)
                .padding(.top, 8)
            taskCard.padding(.top, 28)
            Spacer()
            VStack(spacing: 6) {
                if !sending {
                    Button(action: notNow) {
                        Text("Not now").font(.headline).foregroundStyle(Palette.blue).frame(minHeight: 44)
                    }
                }
                Button(action: sending ? done : review) {
                    Text(sending ? "Done" : "Review task")
                        .font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Palette.blue, in: Capsule())
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.stage.ignoresSafeArea())
    }
}
