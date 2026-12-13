import SwiftUI
import UIKit

// MARK: - DiscoveryView
//
// Native port of relay-prototype/discovery.js: a hand-drawn schematic street map
// (local illustration only — no location or device permissions), a blue pulse
// locator, staggered device pins once found, and a glass bottom shelf.
// The parent overlays a shared 48pt header at the top safe area; no header here.

struct DiscoveryView: View {
    let found: Bool
    let docs: Bool
    let discover: () -> Void
    let back: () -> Void
    let select: (String) -> Void
    /// Devices returned by `RelayBackend.nearbyDevices()`.
    var devices: [NearbyDevice] = DemoBackend.devices
    /// True while discovery is in flight.
    var searching = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shelfHeight: CGFloat = 190

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 640
            let headerClearance: CGFloat = 48
            let field = CGRect(
                x: 0,
                y: headerClearance,
                width: geo.size.width,
                height: max(180, geo.size.height - headerClearance - shelfHeight - 12)
            )

            ZStack(alignment: .topLeading) {
                DiscoLocator(found: found || searching, compact: compact)
                    .position(x: field.minX + field.width * 0.49, y: field.minY + field.height * 0.46)
                    .allowsHitTesting(false)

                if found {
                    ForEach(DiscoPin.layout(devices)) { pin in
                        Button { select(pin.id) } label: {
                            DiscoPinView(pin: pin, compact: compact)
                        }
                        .buttonStyle(DiscoPressStyle())
                        .accessibilityLabel(pin.label)
                        .position(x: field.minX + field.width * pin.x, y: field.minY + field.height * pin.y)
                        .transition(pinTransition(pin))
                    }
                }

                VStack {
                    Spacer(minLength: 0)
                    shelf(compact: compact)
                        .background(GeometryReader { p in
                            Color.clear.preference(key: DiscoShelfHeightKey.self, value: p.size.height)
                        })
                }
                .padding(.horizontal, compact ? 12 : 14)
                .padding(.bottom, compact ? 6 : 10)
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onPreferenceChange(DiscoShelfHeightKey.self) { shelfHeight = $0 }
        .background { DiscoStreetMap().ignoresSafeArea() }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.85), value: found)
    }

    private func pinTransition(_ pin: DiscoPin) -> AnyTransition {
        if reduceMotion { return .opacity.animation(.easeInOut(duration: 0.25)) }
        return AnyTransition.asymmetric(
            insertion: .scale(scale: 0.3, anchor: UnitPoint(x: 0.5, y: 0.7)).combined(with: .opacity)
                .animation(.spring(response: 0.5, dampingFraction: 0.62).delay(pin.delay)),
            removal: .scale(scale: 0.6).combined(with: .opacity).animation(.easeIn(duration: 0.18))
        )
    }

    // MARK: Shelf

    @ViewBuilder private func shelf(compact: Bool) -> some View {
        Group {
            if found {
                HStack(spacing: 14) {
                    Button(action: back) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(DiscoPalette.ink)
                            .frame(width: 44, height: 44)
                            .background(DiscoPalette.faint, in: Circle())
                    }
                    .buttonStyle(DiscoPressStyle())
                    .accessibilityLabel("Back to empty map")

                    VStack(alignment: .leading, spacing: 3) {
                        Text(devices.count == 1 ? "1 helper nearby" : "\(devices.count) helpers nearby")
                            .font(.system(size: compact ? 20 : 24, weight: .bold))
                            .tracking(-0.6)
                        if !compact { brief }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, compact ? 16 : 20)
                .padding(.horizontal, 16)
            } else {
                VStack(alignment: .leading, spacing: compact ? 15 : 20) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Get help nearby")
                                .font(.system(size: compact ? 25 : 29, weight: .bold))
                                .tracking(-0.8)
                            Spacer(minLength: 0)
                            if docs { taskChip }
                        }
                        if !compact { brief }
                    }
                    Button(action: discover) {
                        HStack(spacing: 8) {
                            if searching {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                    .font(.system(size: 17, weight: .semibold))
                            }
                            Text(searching ? "Searching…" : "Find Nearby").font(.system(size: 17, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(
                            LinearGradient(colors: [Color(discoHex: 0x188BFF), Color(discoHex: 0x0069EC)],
                                           startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .clear],
                                                             startPoint: .top, endPoint: .center), lineWidth: 1)
                        )
                        .shadow(color: Color(discoHex: 0x185CD6).opacity(0.25), radius: 5, y: 2)
                    }
                    .buttonStyle(DiscoPressStyle())
                    .disabled(searching)
                    .accessibilityLabel(searching ? "Searching for nearby devices" : "Find Nearby")
                }
                .padding(compact ? 16 : 21)
            }
        }
        .foregroundStyle(DiscoPalette.ink)
        .frame(maxWidth: 560, alignment: .leading)
        .background(DiscoPalette.shelf, in: RoundedRectangle(cornerRadius: compact ? 24 : 30, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: compact ? 24 : 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 24 : 30, style: .continuous)
                .strokeBorder(DiscoPalette.edge, lineWidth: 1)
        )
        .shadow(color: Color(discoHex: 0x345282).opacity(0.13), radius: 19, y: 4)
        .shadow(color: Color(discoHex: 0x223D74).opacity(0.09), radius: 4, y: 1)
        .frame(maxWidth: .infinity)
    }

    private var brief: some View {
        Text(found
             ? "Tap someone to ask their AI helper."
             : (docs ? "Find someone nearby whose AI helper can fix T-17." : "Find people near you whose AI helper can fix your task."))
            .font(.system(size: 15))
            .foregroundStyle(DiscoPalette.soft)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var taskChip: some View {
        Label("T-17", systemImage: "doc.text")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DiscoPalette.blue)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(DiscoPalette.blue.opacity(0.13), in: Capsule())
    }
}

private struct DiscoShelfHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 190
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct DiscoPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.966 : 1)
            .animation(.easeOut(duration: 0.18), value: configuration.isPressed)
    }
}

// MARK: - Pins

private struct DiscoPin: Identifiable {
    enum Kind { case laptop, muse, phone }
    let id: String
    let label: String
    let kind: Kind
    let x: CGFloat
    let y: CGFloat
    let delay: Double
    let screen: [Gradient.Stop]

    /// Map slots matching discovery.js; extra devices wrap around with an offset.
    private static let slots: [(CGFloat, CGFloat)] = [(0.22, 0.26), (0.79, 0.35), (0.39, 0.79), (0.74, 0.7), (0.3, 0.52)]
    private static let screens: [[Gradient.Stop]] = [
        [.init(color: Color(discoHex: 0x564CE0), location: 0.2),
         .init(color: Color(discoHex: 0xA596FF), location: 0.4),
         .init(color: Color(discoHex: 0x52E6FC), location: 0.8)],
        [.init(color: Color(discoHex: 0x731A8D), location: 0),
         .init(color: Color(discoHex: 0xFB699B), location: 0.48),
         .init(color: Color(discoHex: 0xFFB885), location: 1)],
    ]

    static func layout(_ devices: [NearbyDevice]) -> [DiscoPin] {
        devices.enumerated().map { i, device in
            let slot = slots[i % slots.count]
            let wrap = CGFloat(i / slots.count) * 0.06
            return DiscoPin(id: device.id, label: device.name, kind: device.kind == .tablet ? .muse : device.kind == .phone ? .phone : .laptop,
                            x: min(0.9, slot.0 + wrap), y: min(0.9, slot.1 + wrap),
                            delay: 0.09 + Double(i) * 0.18, screen: screens[i % screens.count])
        }
    }
}

private struct DiscoPinView: View {
    let pin: DiscoPin
    let compact: Bool

    var body: some View {
        let d: CGFloat = compact ? 57 : 67
        VStack(spacing: 8) {
            ZStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(DiscoPalette.pin)
                        .frame(width: 12, height: 12)
                        .rotationEffect(.degrees(45))
                        .offset(y: d / 2 - 4)
                    Circle().fill(DiscoPalette.pin).frame(width: d, height: d)
                }
                .compositingGroup()
                .shadow(color: Color(discoHex: 0x172E59).opacity(0.2), radius: 7, y: 4)
                .shadow(color: Color(discoHex: 0x192C4D).opacity(0.16), radius: 1.5, y: 1)

                hardware.scaleEffect(compact ? 1.0 : 1.16)
            }
            .frame(width: d, height: d)

            Text(pin.label)
                .font(.system(size: compact ? 13 : 14, weight: .semibold))
                .tracking(-0.25)
                .foregroundStyle(DiscoPalette.ink)
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 5)
                .background(DiscoPalette.pin, in: Capsule())
                .shadow(color: Color(discoHex: 0x172E59).opacity(0.15), radius: 4, y: 2)
                .fixedSize()
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var hardware: some View {
        switch pin.kind {
        case .laptop:
            ZStack(alignment: .bottom) {
                ZStack {
                    UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 1,
                                           bottomTrailingRadius: 1, topTrailingRadius: 4)
                        .fill(Color(discoHex: 0x16181C))
                        .overlay(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 1,
                                                        bottomTrailingRadius: 1, topTrailingRadius: 4)
                            .stroke(Color(discoHex: 0x878D9B), lineWidth: 1))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(LinearGradient(stops: pin.screen, startPoint: DiscoCSS.start(145), endPoint: DiscoCSS.end(145)))
                        .overlay(
                            Ellipse()
                                .fill(LinearGradient(colors: [.white.opacity(0.65), .clear],
                                                     startPoint: DiscoCSS.start(140), endPoint: DiscoCSS.end(140)))
                                .frame(width: 50, height: 24)
                                .rotationEffect(.degrees(-28))
                                .offset(x: 3, y: 9)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .padding(1.5)
                }
                .frame(width: 33, height: 22)
                .shadow(color: Color(discoHex: 0x13182A).opacity(0.17), radius: 2, y: 3)

                UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7)
                    .fill(LinearGradient(stops: [
                        .init(color: Color(discoHex: 0xE4E9ED), location: 0.35),
                        .init(color: Color(discoHex: 0xA9B1BB), location: 0.5),
                        .init(color: Color(discoHex: 0x898F9C), location: 1),
                    ], startPoint: .top, endPoint: .bottom))
                    .frame(width: 41, height: 4)
                    .offset(y: 3)
            }
            .frame(width: 41, height: 25)
        case .phone:
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(discoHex: 0x16181C))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color(discoHex: 0x878D9B), lineWidth: 1))
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(LinearGradient(stops: pin.screen, startPoint: DiscoCSS.start(145), endPoint: DiscoCSS.end(145)))
                    .padding(1.8)
                Capsule().fill(Color(discoHex: 0x16181C)).frame(width: 7, height: 2.4).offset(y: -12.5)
            }
            .frame(width: 20, height: 34)
            .shadow(color: Color(discoHex: 0x13182A).opacity(0.22), radius: 2, y: 2)
        case .muse:
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [Color(discoHex: 0x1D2354), Color(discoHex: 0x090918)],
                                         startPoint: DiscoCSS.start(130), endPoint: DiscoCSS.end(130)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color(discoHex: 0xA7AEB9), lineWidth: 1.5))
                Circle()
                    .fill(LinearGradient(stops: [
                        .init(color: Color(discoHex: 0xD483FF), location: 0.12),
                        .init(color: Color(discoHex: 0x4F52F6), location: 0.47),
                        .init(color: Color(discoHex: 0x2188FF), location: 1),
                    ], startPoint: DiscoCSS.start(35), endPoint: DiscoCSS.end(35)))
                    .overlay(Circle().fill(RadialGradient(colors: [Color(discoHex: 0x8FFFFF), .clear],
                                                          center: UnitPoint(x: 0.74, y: 0.15),
                                                          startRadius: 0, endRadius: 12)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .padding(5)
                Capsule()
                    .fill(Color(discoHex: 0xA9B1BB))
                    .frame(width: 2, height: 6)
                    .offset(x: 17, y: 2)
            }
            .frame(width: 32, height: 32)
            .shadow(color: Color(discoHex: 0x141B40).opacity(0.38), radius: 1.5, y: 2)
        }
    }
}

// MARK: - Locator

private struct DiscoLocator: View {
    let found: Bool
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let k: CGFloat = compact ? 0.82 : 1
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
            let period = found ? 2.0 : 2.6
            ZStack {
                ForEach(Array([(96.0, 1.0), (186.0, 0.78), (284.0, 0.55)].enumerated()), id: \.offset) { i, ring in
                    let breathe = reduceMotion ? 1 : 1 + 0.025 * sin(t * 1.6 - Double(i) * 0.7)
                    Circle()
                        .fill(DiscoPalette.pulse.opacity(0.38))
                        .overlay(Circle().strokeBorder(DiscoPalette.pulse, lineWidth: 1.4))
                        .frame(width: ring.0 * k, height: ring.0 * k)
                        .scaleEffect(breathe)
                        .opacity(ring.1)
                }
                if !reduceMotion {
                    ForEach(0..<2, id: \.self) { j in
                        let p = ((t / period) + Double(j) * 0.5).truncatingRemainder(dividingBy: 1)
                        Circle()
                            .strokeBorder(DiscoPalette.pulse, lineWidth: 1.5)
                            .frame(width: 166 * k, height: 166 * k)
                            .scaleEffect(0.35 + 1.45 * (1 - pow(1 - p, 2)))
                            .opacity((1 - p) * (found ? 0.95 : 0.7))
                    }
                }
                Circle()
                    .fill(LinearGradient(stops: [
                        .init(color: Color(discoHex: 0x5ABBFF), location: 0),
                        .init(color: Color(discoHex: 0x0477FA), location: 0.7),
                    ], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color(discoHex: 0x1384FC).opacity(0.11)).frame(width: 40, height: 40))
                    .shadow(color: Color(discoHex: 0x0950A7).opacity(0.37), radius: 3.5, y: 2)
            }
        }
        .frame(width: 1, height: 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Street map (port of the discovery.js SVG, viewBox 400×420, slice)

private struct DiscoStreetMap: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let c = DiscoMapColors(dark: dark)
        Canvas(rendersAsynchronously: false) { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(c.water))

            let scale = max(size.width / 400, size.height / 420)
            var g = ctx
            g.translateBy(x: (size.width - 400 * scale) / 2, y: (size.height - 420 * scale) / 2)
            g.scaleBy(x: scale, y: scale)
            g.translateBy(x: 200, y: 194)
            g.rotate(by: .degrees(-17))
            g.translateBy(x: -200, y: -194)

            let round = StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
            func stroke(_ p: Path, _ color: Color, _ w: CGFloat) {
                var s = round; s.lineWidth = w
                g.stroke(p, with: .color(color), style: s)
            }

            g.fill(DiscoMapPaths.land, with: .color(c.land))
            g.fill(DiscoMapPaths.dock, with: .color(c.dock))
            g.fill(DiscoMapPaths.parks, with: .color(c.park))
            stroke(DiscoMapPaths.trails, c.trail, 2)
            stroke(DiscoMapPaths.streets, c.road, 4)
            stroke(DiscoMapPaths.arterials, c.road, 10)
            stroke(DiscoMapPaths.shoreline, c.road, 9)
            stroke(DiscoMapPaths.avenue, c.avenue, 3)

            for label in DiscoMapPaths.labels {
                var l = g
                l.translateBy(x: label.x, y: label.y)
                if label.vertical { l.rotate(by: .degrees(-90)) }
                let text = l.resolve(Text(label.name)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundColor(c.label))
                l.draw(text, at: .zero, anchor: .bottomLeading)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct DiscoMapColors {
    let water, land, park, road, avenue, trail, dock, label: Color
    init(dark: Bool) {
        water = Color(discoHex: dark ? 0x103052 : 0xA5DFFF)
        land = Color(discoHex: dark ? 0x222E40 : 0xECEBEA)
        park = Color(discoHex: dark ? 0x245047 : 0xBCE4C5)
        road = dark ? Color(discoHex: 0x39485C) : Color.white.opacity(0.96)
        avenue = Color(discoHex: dark ? 0x7E6A58 : 0xFFE0A8)
        trail = Color(discoHex: dark ? 0x376956 : 0xDFF5DC)
        dock = Color(discoHex: dark ? 0x35455A : 0xF3F2F0)
        label = dark ? Color(discoHex: 0x9AA8C0) : Color(discoHex: 0x6B7385)
    }
}

private enum DiscoMapPaths {
    struct Label { let name: String; let x: CGFloat; let y: CGFloat; let vertical: Bool }

    static let land = DiscoSVG.path("M-110 -120H275V51L300 70V99H324V148L360 172V206L379 222V251H395L430 295H530V580H-110Z")
    static let dock = DiscoSVG.path("M278 16h58v9h-58zm0 20h44v8h-44zm46 68h41v9h-41zm0 16h55v9h-55zm33 62h42v9h-42zm0 14h26v8h-26zm22 36h46v9h-46z")
    static let parks: Path = {
        var p = Path()
        p.addPath(DiscoSVG.path("M-105 -32H33V24L4 62H-105Z"))
        p.addPath(DiscoSVG.path("M258 91h44v13h21v46l32 23v26h-35l-62-68z"))
        p.addPath(DiscoSVG.path("M-67 213H5V238H36V296H-67Z"))
        p.addRoundedRect(in: CGRect(x: 135, y: 20, width: 59, height: 62), cornerSize: CGSize(width: 5, height: 5))
        p.addRoundedRect(in: CGRect(x: 200, y: 246, width: 57, height: 60), cornerSize: CGSize(width: 4, height: 4))
        p.addRoundedRect(in: CGRect(x: 265, y: 314, width: 118, height: 59), cornerSize: CGSize(width: 4, height: 4))
        return p
    }()
    static let trails = DiscoSVG.path("M139 22l52 56m-53 0l51-54m14 225l51 54m-52 0l52-54M-5 240l35 50M280 91l-5 33 50 57h26M265 343h111")
    static let streets: Path = {
        var p = DiscoSVG.path("M-31 -70V235M-31 294V500M1 -70V235M1 296V500M33 -70V510M65 -70V500M97 -70V500M129 -70V500M161 -70V16M161 84V500M193 -70V500M225 -70V243M225 310V500M257 -70V500M289 133V310M289 376V500M321 169V310M321 376V500M353 208V310M353 376V500M385 265V500M417 293V500M449 293V500")
        p.addPath(DiscoSVG.path("M-90 -20H260M-90 13H257M-90 48H130M194 48H266M-90 80H279M-90 114H256M-90 146H287M-90 179H318M-90 211H347M-90 244H368M-90 277H-50M33 277H195M260 277H390M-90 310H395M-90 343H258M383 343H499M-90 376H500M-90 409H500M-90 442H500"))
        return p
    }()
    static let arterials = DiscoSVG.path("M-80 369L-15 320L76 214L124 179L200 134L286 74M-50 83H278M65 -50V500M-20 311H387")
    static let shoreline = DiscoSVG.path("M270 -40V45Q270 64 284 72L293 78V106H312V140Q312 152 326 162L343 175Q349 180 349 190V198Q349 205 359 214L369 224V246Q369 258 385 263L412 302Q421 312 453 312H530")
    static let avenue = DiscoSVG.path("M-80 369L-15 320L76 214L124 179L200 134L286 74")
    static let labels: [Label] = [
        Label(name: "Union St", x: 83, y: 118, vertical: false),
        Label(name: "Bay St", x: 268, y: 248, vertical: false),
        Label(name: "Green St", x: 80, y: 280, vertical: false),
        Label(name: "Polk St", x: 68, y: 199, vertical: true),
        Label(name: "Hyde St", x: 260, y: 220, vertical: true),
    ]
}

/// Minimal SVG path-data parser (M/L/H/V/Q/Z, absolute + relative) for the static map.
private enum DiscoSVG {
    static func path(_ d: String) -> Path {
        let s = Array(d.utf8)
        var i = 0
        var path = Path()
        var cmd: UInt8 = 0
        var cur = CGPoint.zero
        var start = CGPoint.zero

        func skip() {
            while i < s.count, s[i] == 32 || s[i] == 44 || s[i] == 10 || s[i] == 9 { i += 1 }
        }
        func num() -> CGFloat? {
            skip()
            let begin = i
            if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 }
            var dot = false
            while i < s.count {
                let c = s[i]
                if c >= 48 && c <= 57 { i += 1 }
                else if c == 46 && !dot { dot = true; i += 1 }
                else { break }
            }
            guard i > begin, let v = Double(String(decoding: s[begin..<i], as: UTF8.self)) else { return nil }
            return CGFloat(v)
        }
        func isCommand(_ c: UInt8) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) }

        while true {
            skip()
            guard i < s.count else { break }
            if isCommand(s[i]) {
                cmd = s[i]; i += 1
                if cmd == 90 || cmd == 122 { path.closeSubpath(); cur = start }
                continue
            }
            let rel = cmd >= 97
            let o = rel ? cur : .zero
            switch cmd | 0x20 { // lowercase
            case 109: // m
                guard let x = num(), let y = num() else { return path }
                cur = CGPoint(x: o.x + x, y: o.y + y); start = cur
                path.move(to: cur)
                cmd = rel ? 108 : 76 // implicit lineto
            case 108: // l
                guard let x = num(), let y = num() else { return path }
                cur = CGPoint(x: o.x + x, y: o.y + y); path.addLine(to: cur)
            case 104: // h
                guard let x = num() else { return path }
                cur = CGPoint(x: (rel ? cur.x : 0) + x, y: cur.y); path.addLine(to: cur)
            case 118: // v
                guard let y = num() else { return path }
                cur = CGPoint(x: cur.x, y: (rel ? cur.y : 0) + y); path.addLine(to: cur)
            case 113: // q
                guard let cx = num(), let cy = num(), let x = num(), let y = num() else { return path }
                let control = CGPoint(x: o.x + cx, y: o.y + cy)
                cur = CGPoint(x: o.x + x, y: o.y + y)
                path.addQuadCurve(to: cur, control: control)
            default:
                return path
            }
        }
        return path
    }
}

// MARK: - NovaOrb

/// Gradient Nova sphere with drifting waves and optional ping rings.
/// Layout frame is exactly `size × size`; rings draw outside it and ignore hits.
struct NovaOrb: View {
    let size: CGFloat
    var rings: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
            sphere(t)
                .scaleEffect(reduceMotion ? 1 : 1 + 0.025 * sin(t * 2 * .pi / 6))
                .background {
                    if rings { ringLayer(t).allowsHitTesting(false).accessibilityHidden(true) }
                }
        }
        .frame(width: size, height: size)
    }

    private func sphere(_ t: Double) -> some View {
        let s = size
        let sway = { (period: Double, amp: Double, phase: Double) -> Angle in
            .degrees(amp * sin(t * 2 * .pi / period + phase))
        }
        return ZStack {
            LinearGradient(stops: [
                .init(color: Color(discoHex: 0x468BFF), location: 0.05),
                .init(color: Color(discoHex: 0x312ECE), location: 0.6),
                .init(color: Color(discoHex: 0x90E9FF), location: 1),
            ], startPoint: DiscoCSS.start(145), endPoint: DiscoCSS.end(145))

            RadialGradient(stops: [
                .init(color: Color(discoHex: 0xBFFFFF), location: 0),
                .init(color: Color(discoHex: 0x5DE7FF), location: 0.13 / 0.52),
                .init(color: Color(discoHex: 0x5DE7FF, alpha: 0), location: 1),
            ], center: UnitPoint(x: 0.64, y: 0.06), startRadius: 0, endRadius: s * 0.62)

            RadialGradient(stops: [
                .init(color: Color(discoHex: 0xF3B8FF), location: 0),
                .init(color: Color(discoHex: 0xAC7DFF), location: 0.19 / 0.57),
                .init(color: Color(discoHex: 0xAC7DFF, alpha: 0), location: 1),
            ], center: UnitPoint(x: 0.16, y: 0.8), startRadius: 0, endRadius: s * 0.68)

            wave(left: -0.06, top: 0.18, right: -0.19, bottom: -0.32,
                 angle: .degrees(-38) + sway(9, 6, 0), css: 154, stops: [
                    (0xE9FCFF, 0xA6, 0), (0x62AAFF, 0x44, 0.32), (0x3437EC, 0x44, 0.64), (0x1F2CB7, 0xAA, 1)])
            wave(left: -0.29, top: 0.44, right: -0.12, bottom: -0.04,
                 angle: .degrees(17) + sway(11, 7, 1.3), css: 163, stops: [
                    (0xFFEDFF, 0xAC, 0), (0xCF9FFF, 0x8F, 0.30), (0xC096FF, 0x0A, 0.57)])
            wave(left: 0.13, top: 0.56, right: -0.10, bottom: -0.12,
                 angle: .degrees(-35) + sway(7, 8, 2.1), css: 179, stops: [
                    (0xEFFFFF, 0xAF, 0), (0x25DDFF, 0xAA, 0.35), (0x7984FF, 0x30, 1)])
        }
        .frame(width: s, height: s)
        .clipShape(Circle())
        .overlay(
            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.85), .white.opacity(0.1), Color(discoHex: 0xCCF6FF, alpha: 0.5)],
                               startPoint: .topLeading, endPoint: .bottom),
                lineWidth: max(1, s * 0.022))
        )
        .shadow(color: Color(discoHex: 0x3B4DCB).opacity(scheme == .dark ? 0.55 : 0.4), radius: s * 0.22, y: s * 0.11)
    }

    /// One CSS-inset wave blob (fractions of size; negative = bleeds outside the sphere).
    private func wave(left: CGFloat, top: CGFloat, right: CGFloat, bottom: CGFloat,
                      angle: Angle, css: Double, stops: [(UInt32, UInt32, CGFloat)]) -> some View {
        let s = size
        let w = (1 - left - right) * s
        let h = (1 - top - bottom) * s
        let shape = UnevenRoundedRectangle(topLeadingRadius: min(w, h) * 0.45,
                                           bottomLeadingRadius: min(w, h) * 0.29,
                                           bottomTrailingRadius: min(w, h) * 0.44,
                                           topTrailingRadius: min(w, h) * 0.62,
                                           style: .continuous)
        return shape
            .fill(LinearGradient(stops: stops.map {
                Gradient.Stop(color: Color(discoHex: $0.0, alpha: Double($0.1) / 255), location: $0.2)
            }, startPoint: DiscoCSS.start(css), endPoint: DiscoCSS.end(css)))
            .overlay(shape.stroke(.white.opacity(0.45), lineWidth: max(0.5, s * 0.012)).blur(radius: s * 0.01))
            .frame(width: w, height: h)
            .rotationEffect(angle)
            .position(x: left * s + w / 2, y: top * s + h / 2)
    }

    private func ringLayer(_ t: Double) -> some View {
        let edge = scheme == .dark ? Color.white.opacity(0.22) : Color(discoHex: 0x7DA2FF).opacity(0.55)
        let specs: [(CGFloat, Double)] = [(35, 1), (97, 0.8), (172, 0.61)]
        return ZStack {
            ForEach(Array(specs.enumerated()), id: \.offset) { i, spec in
                let p = reduceMotion ? 0.5 : ((t / 2.7) + Double(i) * (0.8 / 2.7)).truncatingRemainder(dividingBy: 1)
                let fade = reduceMotion ? 1 : (p < 0.15 ? p / 0.15 : (1 - p) / 0.85)
                let d = size + spec.0
                Circle()
                    .strokeBorder(edge, lineWidth: 1)
                    .frame(width: d, height: d)
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.2),
                        .init(color: .black, location: 0.72),
                        .init(color: .clear, location: 1),
                    ], startPoint: .top, endPoint: .bottom))
                    .scaleEffect(reduceMotion ? 1 : 0.86 + 0.16 * p)
                    .opacity(spec.1 * fade)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Shared private helpers

private enum DiscoCSS {
    /// CSS linear-gradient angle → SwiftUI unit points.
    static func start(_ deg: Double) -> UnitPoint {
        let r = deg * .pi / 180
        return UnitPoint(x: 0.5 - sin(r) / 2, y: 0.5 + cos(r) / 2)
    }
    static func end(_ deg: Double) -> UnitPoint {
        let r = deg * .pi / 180
        return UnitPoint(x: 0.5 + sin(r) / 2, y: 0.5 - cos(r) / 2)
    }
}

private enum DiscoPalette {
    static let ink = Color(discoLight: 0x111524, dark: 0xF4F6FF)
    static let soft = Color(discoLight: 0x505970, dark: 0xB9C6DC)
    static let blue = Color(discoLight: 0x075CC2, dark: 0x9BCCFF)
    static let pulse = Color(discoLight: 0x1384FC, dark: 0x5AAEFF)
    static let pin = Color(discoLight: 0xFFFFFF, dark: 0x2A3247)
    static let shelf = Color(discoLight: 0xFFFFFF, lightAlpha: 0.72, dark: 0x222A40, darkAlpha: 0.8)
    static let edge = Color(discoLight: 0xFFFFFF, lightAlpha: 0.64, dark: 0xFFFFFF, darkAlpha: 0.15)
    static let faint = Color(discoLight: 0x14204D, lightAlpha: 0.07, dark: 0xCEDAFF, darkAlpha: 0.1)
}

private extension Color {
    init(discoHex hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    init(discoLight light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) {
        func ui(_ hex: UInt32, _ a: CGFloat) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: a)
        }
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark, darkAlpha) : ui(light, lightAlpha) })
    }
}

#Preview("Discovery") {
    DiscoveryView(found: true, docs: true, discover: {}, back: {}, select: { _ in })
}

#Preview("Nova orb") {
    NovaOrb(size: 120).padding(100)
}
