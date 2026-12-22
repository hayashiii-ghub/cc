import SwiftUI

extension AgentToolsReport {
    var isNewSetup: Bool {
        canSetUp && components.allSatisfy { $0.status == .notInstalled }
    }

    var hasProblem: Bool {
        status == .unknown || components.contains { !$0.canInstall }
    }

    var commandNotice: String? {
        switch cli {
        case .upToDate: nil
        case .notInstalled: skills.contains(where: \.canDisconnect) ? "Not set up" : nil
        case .outdated: "Update available"
        case .blocked, .userModified, .unknown: "Needs attention"
        }
    }

    var connectionSummary: String {
        if hasProblem { return "Needs attention" }
        if components.contains(where: { $0.status == .outdated }) { return "Update available" }
        let count = skills.filter { $0.status == .upToDate }.count
        if count == 0 { return "Connect" }
        return cli == .upToDate ? "\(count) connected" : "Needs attention"
    }
}

extension AgentToolsReport.Component {
    var canInstall: Bool { status == .upToDate || status == .notInstalled || status == .outdated }
    var canDisconnect: Bool { status == .upToDate || status == .outdated }
}

extension AgentToolsStatusController {
    var connectionSummary: String {
        if isInstalling { return "Working…" }
        if isChecking { return "Checking…" }
        if errorMessage != nil { return "Needs attention" }
        return report?.connectionSummary ?? "Checking…"
    }
}

extension AgentToolsReport {
    func state(for skill: Component) -> IntegrationState {
        if skill.status == .unknown || cli == .unknown { return .unavailable }
        if !command.canInstall { return .unavailable }
        if !skill.canInstall {
            // The installer reports one diagnostic in preflight order, which differs from display order.
            let first = [codex, claude, antigravity, grok].firstIndex { $0 == .blocked || $0 == .userModified }
            let ownsDiagnostic = first.map { ["codex", "claude", "antigravity", "grok"][$0] == skill.id } == true
            if ownsDiagnostic, let blocker {
                return .review(blocker, blockerPath.map { URL(fileURLWithPath: $0) })
            }
            return .review("Check the existing cc-box skill. Your files are preserved.", nil)
        }
        if skill.status == .notInstalled { return .connect }
        return cli == .upToDate && skill.status == .upToDate ? .connected : .update
    }
}

struct AgentConnections: View {
    @ObservedObject var tools: AgentToolsStatusController

    var body: some View {
        SetupIntro(title: "File sharing", detail: "Exchange files through Inbox.")
        PreferenceGroup {
            let report = tools.report ?? .unknown
            ForEach(report.skills) { component in
                IntegrationRow(name: component.name, state: state(component, report: report),
                               connect: { tools.change([component.id]) },
                               disconnect: component.canDisconnect ? { tools.change([component.id], disconnect: true) } : nil,
                               removalMessage: "Remove the cc-box skill for this tool. The shared command and your files stay in place.") {
                    AgentMark(id: component.id)
                }
            }
        }
        .disabled(tools.isWorking)
        if let message = tools.errorMessage ?? tools.operationMessage {
            SettingsNote(message, isWarning: tools.errorMessage != nil)
        }
        if let report = tools.report, let notice = report.commandNotice {
            PreferenceGroup {
                if !report.command.canInstall {
                    let problem = report.blocker ?? "Couldn’t verify the shared command. Check the integration again."
                    IntegrationRow(name: "cc-box", state: .review(problem, report.blockerPath.map { URL(fileURLWithPath: $0) }),
                                   connect: {}, disconnect: nil, removalMessage: "") {
                        AgentMark(id: report.command.id)
                    }
                } else {
                    HStack(spacing: 8) {
                        AgentMark(id: report.command.id).frame(width: 24, height: 24).accessibilityHidden(true)
                        Text("cc-box")
                        Spacer(minLength: 0)
                        Text(notice).font(SettingsStyle.note)
                            .foregroundStyle(report.cli == .outdated ? Color.secondary : .orange)
                    }
                    .padding(.horizontal, 12).frame(minHeight: 46)
                    .accessibilityElement(children: .combine)
                    .help("The shared command that copies files for connected AI tools.")
                }
            }
        }
    }

    private func state(_ component: AgentToolsReport.Component, report: AgentToolsReport) -> IntegrationState {
        if tools.workingClients.contains(component.id) { return .working }
        if tools.report == nil { return .checking }
        return report.state(for: component)
    }
}

struct AgentMark: View {
    let id: String

    static let images = (Bundle.module.urls(forResourcesWithExtension: "svg", subdirectory: "AgentMarks") ?? [])
        .reduce(into: [String: NSImage]()) { images, url in
            images[url.deletingPathExtension().lastPathComponent] = NSImage(contentsOf: url)
        }

    var body: some View {
        if id == "cc-box" {
            Image(systemName: "terminal").font(.system(size: 19)).foregroundStyle(Color.ccAccent)
        } else if let image = Self.images[id] {
            let mark = Image(nsImage: image).renderingMode(.template).resizable().scaledToFit()
            switch id {
            case "claude":
                mark.foregroundStyle(SettingsStyle.adaptive(light: 0xC35733, dark: 0xF1916D))
            case "antigravity":
                mark.foregroundStyle(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
            default: mark
            }
        } else {
            Image(systemName: "app").font(.system(size: 19)).foregroundStyle(.secondary)
        }
    }
}
