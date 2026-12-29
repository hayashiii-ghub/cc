import CCCore
import SwiftUI

struct FinderFirstRun: View {
    @ObservedObject var folder: BoxController
    @ObservedObject var tools: AgentToolsStatusController
    let step: Int
    let shortcut: String
    let copyShortcut: String?
    let changeStep: (Int?) -> Void
    @State private var selected: URL?
    @State private var clients: Set<String> = []

    private var selection: URL { selected ?? folder.box.root }

    var body: some View {
        FirstRunPanel(step: step, accent: .ccAccent, skip: { changeStep(nil) },
                      back: step > 0 ? { changeStep(step - 1) } : nil,
                      actionTitle: step == 2 ? (clients.isEmpty ? "Connect" : "Connect \(clients.count)") : "Continue",
                      enabled: step != 2 || (!clients.isEmpty && !tools.isWorking),
                      busy: folder.isCopying || tools.isInstalling, next: advance) {
            CCWordmark(width: 33)
        } content: {
            switch step {
            case 0: location
            case 1: shortcuts
            default: integrations
            }
        }
    }

    private func advance() {
        switch step {
        case 0: folder.select(selection) { changeStep(1) }
        case 1: changeStep(2)
        default: tools.change(clients.sorted()) { changeStep(nil) }
        }
    }

    @ViewBuilder private var location: some View {
        Image(nsImage: BoxFolderIcon.artwork(for: nil) ?? NSWorkspace.shared.icon(for: .folder))
            .resizable().frame(width: 49, height: 49)
        FirstRunTitle(title: "Where should files go?")
        LocationOptions(selection: selection, choose: { selected = $0 }, browse: {
            if let url = folder.chooseFolder(forSetup: true) { selected = url }
        }).disabled(folder.isCopying)
        if let error = folder.locationError {
            SettingsNote(error, isWarning: true)
        } else if CCBox(root: selection).location == .iCloud {
            Text("Files and deletions sync across devices.\nAI and folder links stay on this Mac.")
                .font(SettingsStyle.note).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var shortcuts: some View {
        let copy = copyShortcut.map { "Press \($0)" } ?? "Hold \(shortcut)"
        FirstRunTitle(title: "Open Inbox with \(shortcut)",
                      detail: "\(copy) to copy files to Inbox.")
        FinderExample(showsAI: folder.layout.ai, showsPinned: folder.layout.pinned)
        Text("For quick access, drag the cc folder to Favorites in the Finder sidebar.")
            .font(SettingsStyle.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        Button("Show cc in Finder ↗") { folder.revealEntry() }
            .buttonStyle(SettingsLinkStyle())
    }

    @ViewBuilder private var integrations: some View {
        FirstRunTitle(title: "Share files with AI", detail: "Install cc-box for the tools you select.")
        if let report = tools.report {
            PreferenceGroup {
                ForEach(report.skills) { item in
                    HStack(spacing: 10) {
                        AgentMark(id: item.id).frame(width: 22, height: 22)
                        Text(item.name)
                        Spacer()
                        Toggle(item.name, isOn: Binding(get: { clients.contains(item.id) }, set: { on in
                            if on { clients.insert(item.id) } else { clients.remove(item.id) }
                        }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        .disabled(!item.canInstall || !report.command.canInstall)
                    }
                    .padding(.horizontal, 13).frame(minHeight: 40)
                }
            }.disabled(tools.isWorking)
            if let error = tools.errorMessage {
                SettingsNote(error, isWarning: true)
            } else if report.hasProblem {
                SettingsNote("Check Integrations for details.", isWarning: true)
            }
        }
    }
}

private struct FinderExample: View {
    let showsAI: Bool
    let showsPinned: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach([Color.red, .yellow, .green], id: \.self) { color in
                    Circle().fill(color).frame(width: 8, height: 8)
                }
                Text("Finder").font(SettingsStyle.heading).padding(.leading, 8)
                Spacer()
            }.padding(.horizontal, 12).frame(height: 28)
            Divider()
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Text("Favorites").font(SettingsStyle.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6).frame(height: 22)
                    row("Desktop", "desktopcomputer")
                    row("Downloads", "arrow.down.circle")
                    row("cc", selected: true)
                }.padding(6).frame(width: 122)
                Divider()
                VStack(spacing: 0) {
                    if showsAI { row("AI") }
                    row("Inbox")
                    if showsPinned { row("Pinned") }
                }.padding(6)
            }.frame(height: 100, alignment: .top)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)))
        .accessibilityHidden(true)
    }

    private func row(_ title: String, _ symbol: String = "folder.fill", selected: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(selected ? Color.white : .ccAccent).frame(width: 16)
            Text(title)
        }
        .font(SettingsStyle.note).foregroundStyle(selected ? Color.white : .primary)
        .lineLimit(1).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
        .background(selected ? Color.ccBlue : .clear, in: RoundedRectangle(cornerRadius: 5))
    }
}
