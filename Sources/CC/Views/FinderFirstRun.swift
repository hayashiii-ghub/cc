import CCCore
import SwiftUI

struct FinderFirstRun: View {
    @ObservedObject var folder: BoxController
    @ObservedObject var tools: AgentToolsStatusController
    let step: Int
    let shortcut: String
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
        FirstRunTitle(title: "Where should files go?", detail: CCBox(root: selection).location == .iCloud
            ? "Files and deletions sync to iCloud Drive → cc. AI stays on this Mac." : nil)
        LocationOptions(selection: selection, choose: { selected = $0 }, browse: {
            if let url = folder.chooseFolder() { selected = url }
        }).disabled(folder.isCopying)
        if let error = folder.locationError { SettingsNote(error, isWarning: true) }
    }

    @ViewBuilder private var shortcuts: some View {
        HStack(spacing: 10) {
            ForEach(BoxFolderIcon.Role.allCases, id: \.rawValue) { role in
                Image(nsImage: BoxFolderIcon.artwork(for: role) ?? NSWorkspace.shared.icon(for: .folder))
                    .resizable().frame(width: 40, height: 40).accessibilityLabel(role.rawValue)
            }
        }
        FirstRunTitle(title: "Find your files", detail: "Drag cc Inbox to the Finder sidebar.")
        PreferenceGroup {
            Button(action: folder.open) {
                PreferenceRow("Open in Finder") { Image(systemName: "arrow.up.right") }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        PreferenceGroup {
            PreferenceRow("Open cc Inbox") { Text(shortcut) }
            PreferenceRow("Hold \(shortcut) in Finder", detail: "Copy selected files to cc Inbox.", compact: true) { EmptyView() }
            PreferenceRow("Hold \(shortcut) in Snippets", detail: "Copy the selected file’s text.", compact: true) { EmptyView() }
        }
    }

    @ViewBuilder private var integrations: some View {
        FirstRunTitle(title: "Share files with AI", detail: "Installs cc-box for the selected tools.")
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
