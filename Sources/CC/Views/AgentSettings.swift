import SwiftUI

extension AgentToolsReport {
    var isNewSetup: Bool {
        canSetUp && legacyCLI == .absent && components.allSatisfy { $0.status == .notInstalled }
    }

    var connectionSummary: String {
        if isConfigured { return "\(skills.count) connected" }
        if let change = singleChange, change.status == .notInstalled {
            return "\(change.name) not set up"
        }
        switch status {
        case .notInstalled: return "AI tools not set up"
        case .outdated: return "Update available"
        case .userModified: return "Edited skills found"
        case .unknown: return "Status unavailable"
        case .blocked, .upToDate: return "Setup needs review"
        }
    }
}

extension AgentToolsStatusController {
    var connectionSummary: String {
        if isInstalling { return "Setting up…" }
        if isChecking { return "Checking…" }
        if errorMessage != nil { return "Setup incomplete" }
        return report?.connectionSummary ?? "Checking…"
    }
}

struct AgentSettings: View {
    @ObservedObject var tools: AgentToolsStatusController
    @ObservedObject var sound: ShelfSoundPreferences
    @Binding var expanded: Bool
    @AppStorage("cc.rex") private var rex = true

    var body: some View {
        AgentConnections(tools: tools, disclosure: $expanded)
        PreferenceGroup("Handoff") {
            PreferenceSwitch("Play a sound for new replies", isOn: $sound.isEnabled)
            PreferenceSwitch("Show Rex panes as destinations", isOn: $rex)
        }
    }
}

struct AgentConnections: View {
    @ObservedObject var tools: AgentToolsStatusController
    var disclosure: Binding<Bool>?
    var setupFolder: URL?
    var dismiss: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var expanded: Bool { disclosure?.wrappedValue ?? true }
    private var batch: Bool { expanded && tools.canSetUp && tools.report?.singleChange == nil }

    var body: some View {
        if let setupFolder, let dismiss, let report = tools.report,
           report.isNewSetup || (report.isConfigured && tools.operationMessage != nil) {
            let path = (setupFolder.path as NSString).abbreviatingWithTildeInPath
            let ready = report.isConfigured
            SetupIntro(title: ready ? "Ready to share files" : "Share files with AI",
                       detail: ready ? "Start a new AI session to use cc-box."
                         : "Set up cc-box and four AI tools. They can access files in \(path).")
            PreferenceGroup {
                ForEach(report.skills) { component in
                    row(component, actionable: false, setup: true)
                }
            }
            if let error = tools.errorMessage { SettingsNote(error, isWarning: true) }
            Spacer(minLength: 0)
            if ready {
                SetupFooter(dismiss: dismiss)
            } else {
                SetupFooter(dismiss: dismiss, actionTitle: tools.isInstalling ? "Setting up…" : "Set Up",
                            action: tools.setUp, isBusy: tools.isWorking)
            }
        } else {
            connections
        }
    }

    @ViewBuilder private var connections: some View {
        PreferenceGroup {
            if let disclosure {
                header(disclosure)
            } else if tools.isWorking || tools.report == nil {
                PreferenceRow(tools.connectionSummary) { ProgressView().controlSize(.small) }
            } else if batch {
                PreferenceRow(tools.connectionSummary) {
                    Button(tools.setupTitle, action: tools.setUp).buttonStyle(ClipPrimaryButton())
                }
            }
            if expanded, let report = tools.report {
                if let reason = report.blocker {
                    PreferenceRow("Needs review", detail: reason) {
                        if let path = report.blockerPath {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            }.buttonStyle(ClipLinkButton())
                        }
                    }
                }
                let singleChange = report.singleChange?.id
                ForEach(disclosure == nil ? report.skills : report.components) { component in
                    row(component, actionable: component.id == singleChange)
                }
            }
        }
        .onChange(of: tools.needsAttention, initial: true) { _, needed in disclosure?.wrappedValue = needed }
        if disclosure == nil, let report = tools.report {
            PreferenceGroup {
                row(report.command, actionable: report.singleChange?.id == report.command.id)
            }
        }
        if let error = tools.errorMessage {
            SettingsNote(error, isWarning: true)
        } else if tools.operationMessage != nil && (disclosure == nil || !expanded) {
            Text("Start a new assistant session.")
                .font(ShelfType.note).foregroundStyle(.secondary).padding(.horizontal, 13)
        }
    }

    private func header(_ disclosure: Binding<Bool>) -> some View {
        let summary = tools.connectionSummary
        return HStack(spacing: 8) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { disclosure.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 8) {
                    if tools.isWorking || tools.report == nil {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: tools.needsAttention ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 15)).foregroundStyle(tools.needsAttention ? Color.orange : .green)
                            .accessibilityHidden(true)
                    }
                    Text(summary).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if !batch {
                        Text(expanded ? "Hide" : "Details").font(ShelfType.note).foregroundStyle(.secondary)
                            .fixedSize()
                    }
                    Image(systemName: "chevron.down").font(ShelfType.metadata).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0)).accessibilityHidden(true)
                }
                .frame(minHeight: 42).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("AI Tools, \(summary)")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityHint(expanded ? "Hide details" : "Show details")
            .help(expanded ? "Hide details (Esc)" : "Show details")
            if batch {
                Button(tools.setupTitle, action: tools.setUp).buttonStyle(ClipPrimaryButton())
            }
        }
        .padding(.horizontal, 13)
    }

    private func row(_ component: AgentToolsReport.Component, actionable: Bool, setup: Bool = false) -> some View {
        let compact = disclosure != nil
        let command = component.id == "cc-box"
        return HStack(spacing: 9) {
            if !compact {
                AgentMark(id: component.id)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(component.name).font(compact ? SettingsStyle.note : SettingsStyle.action)
                if command && !compact {
                    Text("Shared file transfer tool").font(SettingsStyle.note).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if actionable && !tools.isWorking {
                Button(component.status == .notInstalled ? "Set Up" : "Update", action: tools.setUp)
                    .buttonStyle(ClipPrimaryButton())
                    .padding(.vertical, 4)
                    .accessibilityLabel("\(component.status == .notInstalled ? "Set up" : "Update") \(component.name)")
            } else if !compact && !command && component.status == .upToDate {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16)).foregroundStyle(.green)
                    .accessibilityLabel("Connected").help("Connected")
            } else {
                Text(statusText(component)).foregroundStyle(.secondary).fixedSize()
            }
        }
        .font(SettingsStyle.note).padding(.horizontal, 13).frame(minHeight: compact ? 30 : setup ? 42 : 52)
        .accessibilityElement(children: .contain)
    }

    private func statusText(_ component: AgentToolsReport.Component) -> String {
        switch component.status {
        case .upToDate: component.id == "cc-box" ? "Up to date" : "Connected"
        case .notInstalled: "Not set up"
        case .outdated: "Update available"
        case .blocked, .userModified: "Needs review"
        case .unknown: "Unavailable"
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
