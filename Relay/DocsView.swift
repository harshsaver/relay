import SwiftUI
import UIKit

/// Docs That Run — T-17 "Send a message" companion page (fictional Messenger SDK v2.4.0).
/// Runs a real, local, deterministic check: the example's field must equal the SDK's required field.
struct DocsView: View {
    let fixed: Bool
    let handOff: () -> Void
    let reset: () -> Void
    let close: () -> Void
    var approve: () -> Void = {}
    /// In live mode: the revision the server returned and its reviewer's verdict.
    var live: HandoffSnapshot.Result? = nil

    @State private var phase: Phase = .idle
    @State private var runTask: Task<Void, Never>?
    @State private var didHandOff = false

    private var field: String {
        if let live { return live.field ?? "?" }
        return fixed ? Check.required : Check.authored
    }

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    toolbar
                    titleBlock
                    editorCard
                    if fixed { diffCard }
                    resultCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .tint(Palette.blue)
        .sensoryFeedback(trigger: phase) { _, new in
            if case .done(let outcome) = new { return outcome.passed ? .success : .error }
            return nil
        }
        .onAppear { if fixed { run() } }
        .onChange(of: fixed) { _, isFixed in
            cancel()
            phase = .idle
            didHandOff = false
            if isFixed { run() }
        }
        .onDisappear { cancel() }
    }

    // MARK: Sections

    private var toolbar: some View {
        HStack(spacing: 10) {
            CircleButton(symbol: "xmark", label: "Close", action: close)
            Spacer(minLength: 4)
            HStack(spacing: 7) {
                Image(systemName: "book.pages.fill").foregroundStyle(Palette.bell)
                Text("Docs That Run").fontWeight(.semibold)
            }
            .font(.subheadline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            CircleButton(symbol: "arrow.counterclockwise", label: "Restart demo", action: restart)
        }
        .padding(.top, 6)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { crumb; Spacer(minLength: 6); Pill("SDK v2.4.0"); Pill("T-17", strong: true) }
                VStack(alignment: .leading, spacing: 8) { crumb; HStack(spacing: 6) { Pill("SDK v2.4.0"); Pill("T-17", strong: true) } }
            }
            Text("Send a message")
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.8)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("Deliver a text message to a user with \(Text("client.send").font(.system(.subheadline, design: .monospaced)).foregroundStyle(Palette.ink)). Run this example without sending a real message.")
                .font(.subheadline)
                .foregroundStyle(Palette.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var crumb: some View {
        HStack(spacing: 4) {
            Text("Docs")
            Image(systemName: "chevron.right").font(.caption2.weight(.bold))
            Text("Messaging").foregroundStyle(Palette.ink)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Palette.soft)
    }

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Text("TS")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Color(hex: 0x3178C6), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Text("send.ts").font(.system(.subheadline, design: .monospaced).weight(.semibold))
                if fixed { Pill(live == nil ? "Fix preview" : "Reviewed revision", tint: Palette.green) }
                Spacer(minLength: 6)
                runButton
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider().overlay(Palette.rule)

            VStack(alignment: .leading, spacing: 0) {
                CodeLine(n: 1) { Text("\(kw("const")) client = \(kw("new")) \(fn("Messenger"))()") }
                CodeLine(n: 2) { Text(" ") }
                CodeLine(n: 3, mark: lineMark) {
                    if let live, live.returnedLine != Check.template(field) {
                        // The returned line isn't the usual shape: show it as the server sent it.
                        Text(live.returnedLine).foregroundStyle(fieldColor)
                    } else {
                        Text("\(kw("await")) client.\(fn("send"))({ \(Text(field).foregroundStyle(fieldColor).fontWeight(.semibold)): \(str("\"Hello\"")) })")
                    }
                }
            }
            .padding(.vertical, 10)
            .font(.system(size: 12.8, design: .monospaced))
            .foregroundStyle(Palette.ink)
        }
        .glassCard()
    }

    private var runButton: some View {
        Button(action: run) {
            HStack(spacing: 6) {
                if phase == .running {
                    ProgressView().controlSize(.mini).tint(.white)
                } else {
                    Image(systemName: "play.fill").font(.caption.weight(.bold))
                }
                Text(phase == .running ? "Running" : "Run").font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Palette.blueFill, in: Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(phase == .running)
        .accessibilityLabel("Run example")
    }

    private var diffCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass").foregroundStyle(Palette.green)
                Text("Proposed fix").font(.subheadline.weight(.semibold))
                Spacer()
                Text("send.ts · Line 3").font(.caption).foregroundStyle(Palette.soft)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let live {
                    ForEach(Array(live.diffRows.enumerated()), id: \.offset) { _, row in
                        DiffRow(sign: row.added ? "+" : "−", tint: row.added ? Palette.green : Palette.red, text: row.text,
                                word: HandoffSnapshot.Result.field(in: row.text) ?? row.text)
                    }
                } else {
                    DiffRow(sign: "−", tint: Palette.red, text: "client.send({ \(Check.authored): \"Hello\" })", word: Check.authored)
                    DiffRow(sign: "+", tint: Palette.green, text: "client.send({ \(Check.required): \"Hello\" })", word: Check.required)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            HStack(spacing: 6) {
                Text(Check.authored).strikethrough().foregroundStyle(Palette.red)
                Image(systemName: "arrow.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.soft)
                Text(Check.required).foregroundStyle(Palette.green)
            }
            .font(.system(.footnote, design: .monospaced).weight(.semibold))
        }
        .padding(16)
        .glassCard()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    @ViewBuilder private var resultCard: some View {
        switch phase {
        case .idle, .running:
            HStack(spacing: 12) {
                Image(systemName: phase == .running ? "hourglass" : "play.circle")
                    .font(.title3)
                    .foregroundStyle(Palette.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(phase == .running ? "Checking against SDK v2.4.0…" : "Ready to run")
                        .font(.subheadline.weight(.semibold))
                    Text("Verifies the field \(code(field)) matches the SDK’s required \(code(Check.required)).")
                        .font(.footnote).foregroundStyle(Palette.soft)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .glassCard()

        case .done(let outcome):
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: outcome.passed ? "checkmark.seal.fill" : "xmark.octagon.fill")
                        .font(.title2)
                        .foregroundStyle(outcome.passed ? Palette.green : Palette.red)
                        .symbolEffect(.bounce, value: outcome)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(outcome.passed ? "1 check passing" : "1 failing check")
                            .font(.headline)
                            .foregroundStyle(outcome.passed ? Palette.green : Palette.red)
                        Text(outcome.detail).font(.footnote).foregroundStyle(Palette.soft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                if outcome.passed {
                    Button(action: approve) {
                        Label("Approve preview", systemImage: "checkmark.circle.fill")
                            .font(.headline).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Palette.blueFill, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    HStack(spacing: 8) {
                        Image(systemName: live == nil ? "timer" : "checkmark.shield")
                        Text(live == nil ? "Only the maintainer can publish this change." : "You approve this exact revision. Nothing is deployed.")
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.soft)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                    .background(Palette.faint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Button {
                        didHandOff = true
                        handOff()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "dot.radiowaves.left.and.right").font(.headline)
                            Text(didHandOff ? "Handing Off…" : "Hand Off").font(.headline)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Palette.blueFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: Palette.bell.opacity(0.35), radius: 14, y: 6)
                    }
                    .buttonStyle(PressStyle())
                    Text("Choose a nearby device to share line 3 of send.ts.")
                        .font(.caption).foregroundStyle(Palette.soft)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(16)
            .glassCard(tint: outcome.passed ? Palette.green : Palette.red)
            .transition(.scale(scale: 0.97).combined(with: .opacity))
        }
    }

    // MARK: Behaviour

    private var lineMark: Color? {
        guard case .done(let outcome) = phase else { return nil }
        return outcome.passed ? Palette.green : Palette.red
    }

    private var fieldColor: Color {
        if case .done(let outcome) = phase { return outcome.passed ? Palette.green : Palette.red }
        return fixed ? Palette.green : Palette.ink
    }

    private func run() {
        cancel()
        let checked = field
        withAnimation(.snappy) { phase = .running }
        runTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                phase = .done(live.map { Check.run(field: checked, reviewed: $0) } ?? Check.run(field: checked))
            }
        }
    }

    private func restart() {
        cancel()
        withAnimation(.snappy) { phase = .idle }
        didHandOff = false
        reset()
    }

    private func cancel() {
        runTask?.cancel()
        runTask = nil
    }

    private func kw(_ s: String) -> Text { Text(s).foregroundStyle(Palette.keyword) }
    private func fn(_ s: String) -> Text { Text(s).foregroundStyle(Palette.blue) }
    private func str(_ s: String) -> Text { Text(s).foregroundStyle(Palette.string) }
    private func code(_ s: String) -> Text { Text(s).font(.system(.footnote, design: .monospaced).weight(.semibold)).foregroundStyle(Palette.ink) }
}

// MARK: - Local deterministic check

extension DocsView {
    enum Phase: Equatable {
        case idle, running
        case done(Check.Outcome)
    }

    enum Check {
        static let authored = ExampleTask.original
        static let required = ExampleTask.required

        struct Outcome: Equatable {
            let passed: Bool
            let detail: String
        }

        static func run(field: String) -> Outcome {
            if ExampleTask.capture(field) == "Hello" {
                return Outcome(passed: true, detail: "client.send accepted { \(required) } · SDK v2.4.0")
            }
            return Outcome(passed: false, detail: "Unknown field “\(field)”. SDK v2.4.0 requires “\(required)”.")
        }

        /// Live: the returned revision must pass here too, and the independent review must have passed it.
        /// A local check alone never counts as the review.
        static func run(field: String, reviewed result: HandoffSnapshot.Result) -> Outcome {
            let local = run(field: field)
            guard local.passed else { return local }
            guard result.reviewerPassed else {
                return Outcome(passed: false, detail: result.reason ?? "The independent review hasn’t passed this revision.")
            }
            let digest = result.reviewedDigest?.replacingOccurrences(of: "sha256:", with: "").prefix(12) ?? ""
            return Outcome(passed: true, detail: "Reviewer passed \(result.checks.review?.count ?? 0) protected checks · \(digest)")
        }

        static func template(_ field: String) -> String { "await client.send({ \(field): \"Hello\" })" }
    }
}

// MARK: - Components

private struct CodeLine<Content: View>: View {
    let n: Int
    var mark: Color? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 10) {
            Text("\(n)")
                .foregroundStyle(Palette.soft.opacity(0.7))
                .frame(width: 14, alignment: .trailing)
            content()
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            if let mark {
                ZStack(alignment: .leading) {
                    mark.opacity(0.11)
                    mark.frame(width: 3)
                }
            }
        }
    }
}

private struct DiffRow: View {
    let sign: String
    let tint: Color
    let text: String
    let word: String

    var body: some View {
        HStack(spacing: 10) {
            Text(sign).fontWeight(.bold).foregroundStyle(tint).frame(width: 12)
            Text(text).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .font(.system(size: 13.5, design: .monospaced))
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tint.opacity(0.12))
        .accessibilityLabel("\(sign == "+" ? "Added" : "Removed") \(word)")
    }
}

private struct Pill: View {
    let text: String
    var strong = false
    var tint: Color? = nil
    init(_ text: String, strong: Bool = false, tint: Color? = nil) {
        self.text = text; self.strong = strong; self.tint = tint
    }
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint ?? (strong ? Palette.blue : Palette.soft))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background((tint ?? (strong ? Palette.blue : Palette.ink)).opacity(strong || tint != nil ? 0.13 : 0.07), in: Capsule())
            .fixedSize()
    }
}

private struct CircleButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 38, height: 38)
                .background(Palette.glass, in: Circle())
                .overlay(Circle().strokeBorder(Palette.edge, lineWidth: 1))
                .shadow(color: Palette.shade, radius: 8, y: 3)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

#Preview("Failing") {
    DocsView(fixed: false, handOff: {}, reset: {}, close: {})
}

#Preview("Fixed · dark") {
    DocsView(fixed: true, handOff: {}, reset: {}, close: {})
        .preferredColorScheme(.dark)
}
