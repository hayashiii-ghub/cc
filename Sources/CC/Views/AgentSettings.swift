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
        if count == 0 { return "Set Up" }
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

struct AgentConnections: View {
    @ObservedObject var tools: AgentToolsStatusController
    @State private var removing: AgentToolsReport.Component?

    var body: some View {
        SetupIntro(title: "File sharing", detail: tools.errorMessage ?? tools.operationMessage
                   ?? "Exchange files through cc Inbox.",
                   isWarning: tools.errorMessage != nil)
        if let report = tools.report {
            PreferenceGroup {
                ForEach(report.skills) { component in
                    HStack(spacing: 8) {
                        AgentMark(id: component.id).frame(width: 24, height: 24).accessibilityHidden(true)
                        Text(component.name)
                        Spacer(minLength: 0)
                        if !component.canInstall || !report.command.canInstall {
                            Text("Needs attention").foregroundStyle(.orange).font(SettingsStyle.note)
                        } else if component.status == .upToDate && report.cli == .upToDate {
                            ConnectedLabel()
                        } else {
                            let title = component.status == .notInstalled ? "Set Up" : "Update"
                            Button(title) { tools.change([component.id]) }
                                .buttonStyle(SettingsActionButton())
                                .accessibilityLabel("\(title) \(component.name)")
                        }
                        if component.canDisconnect {
                            IntegrationMenu(name: component.name) {
                                Button("Disconnect…", role: .destructive) { removing = component }
                            }
                        } else if report.skills.contains(where: \.canDisconnect) {
                            Color.clear.frame(width: 24, height: 1)
                        }
                    }
                    .padding(.horizontal, 12).frame(minHeight: 46)
                }
            }
            .disabled(tools.isWorking)
            .confirmationDialog("Disconnect \(removing?.name ?? "this tool")?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible) {
                if let target = removing {
                    Button("Disconnect", role: .destructive) { tools.change([target.id], disconnect: true) }
                }
                Button("Cancel", role: .cancel) { removing = nil }
            } message: {
                Text("Remove this tool’s cc-box skill. The shared command and your files stay in place.")
            }
            if let notice = report.commandNotice {
                PreferenceGroup {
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
            if let reason = report.blocker {
                PreferenceGroup {
                    PreferenceRow("Needs attention", detail: reason) {
                        if let path = report.blockerPath {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            }.buttonStyle(ClipLinkButton())
                        }
                    }
                }
            }
        }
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
