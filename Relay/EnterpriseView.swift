import SwiftUI

/// "Relay for Enterprise": the security, identity and compliance story, in Settings-style lists.
/// Items marked `.live` are real in this build; edit `status` text below to match the business.
struct EnterpriseView: View {
    @State private var contacted = false

    private enum Status {
        case live, plan, progress, planned, request
        var text: String {
            switch self {
            case .live: "In this app"
            case .plan: "Enterprise plan"
            case .progress: "In progress"
            case .planned: "Planned"
            case .request: "On request"
            }
        }
        var color: Color { self == .live ? Palette.green : Palette.soft }
    }

    private struct Item: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let detail: String
        let status: Status
    }

    private var sections: [(String, [Item])] {[
        ("Control", [
            Item(symbol: "hand.raised.fill", title: "Owner approval", detail: "Nothing runs until the owner says yes", status: .live),
            Item(symbol: "timer", title: "Time-limited access", detail: "Every grant expires after 10 minutes", status: .live),
            Item(symbol: "xmark.octagon.fill", title: "Revoke anytime", detail: "Stop an agent mid-run", status: .live),
            Item(symbol: "lock.slash.fill", title: "No production access", detail: "Agents work on a copy in a sandbox", status: .live),
        ]),
        ("Security", [
            Item(symbol: "lock.shield.fill", title: "Post-quantum encryption",
                 detail: TaskEnvelope.postQuantum ? "X-Wing (ML-KEM-768 + X25519) HPKE" : "HPKE on this device",
                 status: .live),
            Item(symbol: "signature", title: "Signed audit log", detail: "Every step signed with ML-DSA-65, tamper-evident", status: .live),
            Item(symbol: "arrow.up.doc.fill", title: "SIEM export", detail: "Splunk, Datadog, Sentinel", status: .plan),
            Item(symbol: "key.fill", title: "Bring your own key", detail: "Customer-managed encryption keys", status: .plan),
            Item(symbol: "globe.europe.africa.fill", title: "Data residency", detail: "US or EU", status: .plan),
        ]),
        ("Identity & access", [
            Item(symbol: "person.badge.key.fill", title: "SAML 2.0 single sign-on", detail: "Okta, Microsoft Entra ID, Google Workspace", status: .plan),
            Item(symbol: "person.3.fill", title: "SCIM provisioning", detail: "Add and remove people automatically", status: .plan),
            Item(symbol: "person.crop.circle.badge.checkmark", title: "Roles and policies", detail: "Choose which agents and repos are allowed", status: .plan),
            Item(symbol: "iphone.gen3.badge.exclamationmark", title: "Device trust", detail: "Only managed (MDM) devices can hand off", status: .plan),
        ]),
        ("Compliance", [
            Item(symbol: "checkmark.seal.fill", title: "SOC 2 Type II", detail: "Independent security audit", status: .progress),
            Item(symbol: "checkmark.seal", title: "ISO 27001", detail: "Information security management", status: .planned),
            Item(symbol: "doc.text.fill", title: "GDPR and DPA", detail: "Data processing agreement", status: .request),
            Item(symbol: "cross.case.fill", title: "HIPAA BAA", detail: "For healthcare teams", status: .request),
        ]),
    ]}

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "building.2.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(Palette.blue, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    Text("Relay for Enterprise").font(.title2.bold())
                    Text("Let agents help across your company without losing control of your code.")
                        .font(.subheadline).foregroundStyle(Palette.soft).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }

            ForEach(sections, id: \.0) { section in
                Section(section.0) {
                    ForEach(section.1) { item in
                        HStack(spacing: 14) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(item.status == .live ? Palette.green : Palette.blue,
                                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.body)
                                Text(item.detail).font(.footnote).foregroundStyle(Palette.soft)
                            }
                            Spacer(minLength: 8)
                            Text(item.status.text)
                                .font(.footnote.weight(item.status == .live ? .semibold : .regular))
                                .foregroundStyle(item.status.color)
                                .multilineTextAlignment(.trailing)
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            Section {
                Button {
                    contacted = true
                } label: {
                    Text("Talk to sales").font(.headline).frame(maxWidth: .infinity, minHeight: 30)
                }
            } footer: {
                Text("“In this app” features run in this build. Others are part of the Enterprise plan or underway.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Enterprise")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Thanks!", isPresented: $contacted) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Relay team will get in touch.")
        }
    }
}

#Preview {
    NavigationStack { EnterpriseView() }
}
