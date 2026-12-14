import SwiftUI

/// Details of the Factory Environment an agent's Droid starts from. Follows Factory's model: an
/// Environment is repositories plus setup commands, built ahead of time into a snapshot. Each task
/// gets a fresh instance of the last successful build, and only a Ready Environment can launch one.
/// The values in the demo are sample data.
struct EnvironmentSheet: View {
    let environment: FactoryEnvironment
    let agent: AgentProfile
    let task: RelayTask

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.title2).foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(Palette.blue, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(environment.name).font(.title3.bold())
                            Text("Factory Environment · \(agent.owner)’s team").font(.subheadline).foregroundStyle(Palette.soft)
                        }
                        Spacer()
                        Label(environment.status, systemImage: "checkmark.circle.fill")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Palette.green)
                    }
                    .padding(.vertical, 4)
                }

                Section("Snapshot") {
                    row("Repository", environment.repository)
                    row("Setup", environment.setup, mono: true)
                    if !environment.tools.isEmpty { row("Tools", environment.tools) }
                    if !environment.lastBuild.isEmpty { row("Last successful build", environment.lastBuild) }
                }

                Section {
                    row("Instance", "Fresh for \(task.id)")
                    row("Droid", agent.runtime)
                    row("Autonomy", environment.autonomy)
                    row("Allowed", task.scope)
                } header: {
                    Text("This task")
                } footer: {
                    Text("\(agent.name) works on its own instance of the snapshot. Its changes never touch the Environment or another Droid’s files, and the instance is cleaned up when it goes idle.")
                }

                Section {
                    point("arrow.triangle.2.circlepath", "Factory rebuilds the Environment every few hours and promotes only validated builds.")
                    point("hand.raised", "Admins decide which hosts, commands, connectors and skills a Droid can use. Blocked commands stop before they run.")
                    point("square.on.square", "Parallel tasks get separate instances of the same baseline.")
                } header: {
                    Text("How Factory runs it")
                } footer: {
                    Text("Sample Environment for this demo.")
                }
            }
            .navigationTitle("Environment")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Palette.soft)
            Spacer(minLength: 12)
            Text(value)
                .font(mono ? .system(.subheadline, design: .monospaced) : .subheadline.weight(.medium))
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Palette.blue)
        }
    }
}

#Preview {
    EnvironmentSheet(environment: DemoBackend.docsEnvironment, agent: DemoBackend.richAgent,
                     task: DemoBackend().currentTask(docs: true))
}
