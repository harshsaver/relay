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
    }

    private(set) var peerName: String?
    private(set) var event: Event?
    var owner = "Harsh" { didSet { if owner != oldValue { restart() } } }
    var holding = false { didSet { if holding != oldValue { sendState() } } }
    var title = "Fix the docs example" { didSet { if title != oldValue { sendState() } } }

    private static let service = "relay-tap"
    private let window: TimeInterval = 0.6
    private let threshold = 1.25 // g of user acceleration
    private let token = UUID().uuidString

    private var me: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private let motion = CMMotionManager()

    private var lastLocalBump: Date?
    private var lastPeerBump: Date?
    private var peerHolding = false
    private var peerTitle = ""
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
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
        motion.stopDeviceMotionUpdates()
        (me, session, advertiser, browser) = (nil, nil, nil, nil)
        peerName = nil
    }

    private func restart() { stop(); start() }

    /// iOS pauses Multipeer when the app leaves the foreground; start fresh when it's back.
    func resume() {
        if let session, !session.connectedPeers.isEmpty { return }
        restart()
    }

    func dismiss() { event = nil }

    /// Stage backup: long-press the status pill to fire the effect on both phones.
    func forceTap() {
        guard peerName != nil else { return }
        send(["type": "force"])
        fire()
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
            if let peer = self.lastPeerBump, abs(now.timeIntervalSince(peer)) < self.window { self.fire() }
        }
    }

    // MARK: Matching

    private func fire() {
        guard event == nil, let peer = peerName else { return }
        lastLocalBump = nil
        lastPeerBump = nil
        let sending: Bool
        if holding != peerHolding { sending = holding }
        else { sending = token < peerToken } // tie-break, same answer on both phones
        let person = peer.components(separatedBy: "’").first ?? peer
        event = Event(role: sending ? .sending : .receiving, peer: person, title: sending ? title : peerTitle)
    }

    // MARK: Messages

    private func sendState() { send(["type": "state", "holding": holding ? "1" : "0", "title": title, "t": token]) }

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
            peerToken = message["t"] ?? ""
        case "bump":
            let now = Date()
            lastPeerBump = now
            if let local = lastLocalBump, abs(now.timeIntervalSince(local)) < window { fire() }
        case "force":
            fire()
        default: break
        }
    }
}

extension TapLink: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        tapLog("state \(peerID.displayName) -> \(state.rawValue)")
        DispatchQueue.main.async {
            switch state {
            case .connected:
                self.peerName = peerID.displayName
                self.sendState()
            case .notConnected:
                if self.peerName == peerID.displayName { self.peerName = nil }
                // Re-browse so the peer is "found" again and the pair can reconnect.
                if session.connectedPeers.isEmpty {
                    self.browser?.stopBrowsingForPeers()
                    self.browser?.startBrowsingForPeers()
                }
            default: break
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let message = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        DispatchQueue.main.async { self.receive(message) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension TapLink: MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        tapLog("invited by \(peerID.displayName)")
        DispatchQueue.main.async { invitationHandler(self.session != nil, self.session) }
    }

    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        tapLog("found \(peerID.displayName) info=\(info ?? [:])")
        DispatchQueue.main.async {
            // Only one side invites, so the pair never double-connects.
            guard let session = self.session, let theirs = info?["t"], self.token < theirs,
                  !session.connectedPeers.contains(peerID) else { return }
            browser.invitePeer(peerID, to: session, withContext: nil, timeout: 10)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) { tapLog("lost \(peerID.displayName)") }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) { tapLog("browse failed \(error)") }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) { tapLog("advertise failed \(error)") }
}

// MARK: - Nearby banner

/// Large banner shown while another Relay phone is connected. Long-press is a stage backup for the tap.
struct TapPill: View {
    let link: TapLink

    var body: some View {
        if let peer = link.peerName {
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
                    Button(action: done) {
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
