import CCCore
import SwiftUI

struct LocationOptions: View {
    let selection: URL
    let choose: (URL) -> Void
    let browse: () -> Void

    @State private var custom: URL?

    var body: some View {
        let location = CCBox(root: selection).location
        VStack(alignment: .leading, spacing: 12) {
            PreferenceGroup {
                SettingsOption(title: "On This Mac", subtitle: (CCBox.defaultURL.path as NSString).abbreviatingWithTildeInPath,
                               symbol: "desktopcomputer", selected: location == .local) {
                    choose(CCBox.defaultURL)
                }
                SettingsOption(title: "iCloud Drive", subtitle: "iCloud Drive/cc", symbol: "icloud", selected: location == .iCloud) {
                    choose(CCBox.iCloudURL)
                }
                if let url = location == .custom ? selection : custom {
                    SettingsOption(title: url.lastPathComponent, subtitle: (url.path as NSString).abbreviatingWithTildeInPath,
                                   symbol: "folder", selected: location == .custom) {
                        choose(url)
                    }
                    .help(url.path)
                }
            }
            .onChange(of: selection, initial: true) {
                if location == .custom { custom = selection }
            }
            SettingsAddButton(title: "Choose Folder…", action: browse)
        }
    }
}

struct LocationSettings: View {
    @ObservedObject var folder: BoxController
    @State private var pending: URL?

    private var useCloud: Bool {
        pending.map { CCBox(root: $0).location == .iCloud } ?? false
    }

    var body: some View {
        LocationOptions(selection: folder.box.root, choose: choose, browse: {
            guard let url = folder.chooseFolder(), url.standardizedFileURL.path != folder.box.root.path else { return }
            if CCBox(root: url).location == .iCloud { choose(url) }
            else { folder.select(url) }
        })
            .disabled(folder.isCopying)
            .confirmationDialog(useCloud ? "Use iCloud Drive?" : "Change storage?", isPresented: Binding(
                get: { pending != nil }, set: { if !$0 { pending = nil } }
            ), titleVisibility: .visible, presenting: pending) { url in
                Button(useCloud ? "Use iCloud" : "Use Folder") { folder.select(url) }
                Button("Cancel", role: .cancel) {}
            } message: { url in
                if CCBox(root: url).location == .iCloud {
                    Text("Inbox and Pinned sync across devices, including deletions. Existing files won’t move.")
                } else {
                    Text("Use \((url.path as NSString).abbreviatingWithTildeInPath) for Inbox and Pinned. Existing files won’t move.")
                }
            }
        if let error = folder.locationError {
            SettingsNote(error, isWarning: true)
            if let retry = folder.cloudRetry {
                Button("Retry") {
                    switch retry {
                    case .select: pending = CCBox.iCloudURL
                    case .check: folder.observeExistingFolder()
                    }
                }
                .buttonStyle(SettingsActionButton())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 13)
                .disabled(folder.isCopying || folder.accessNote == .checking)
            }
        }
    }

    private func choose(_ url: URL) {
        if url.standardizedFileURL.path != folder.box.root.path { pending = url }
    }
}

struct AIFolderSettings: View {
    @ObservedObject var folder: BoxController
    @State private var removing: URL?

    var body: some View {
        Text("Edits change the original files.")
            .font(SettingsStyle.note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, PanelLayout.horizontalInset)
        PreferenceGroup {
            ForEach(AICategory.allCases, id: \.self) { category in
                PreferenceSwitch(category.rawValue, isOn: Binding(
                    get: { folder.categories.contains(category) },
                    set: { enabled in
                        var next = folder.categories
                        if enabled { next.insert(category) } else { next.remove(category) }
                        folder.updateAI(next)
                    }
                ))
            }
        }
        .disabled(folder.isCopying)
        if !folder.projects.isEmpty {
            PreferenceGroup {
                ForEach(folder.projects, id: \.path) { project in
                    PreferenceRow(project.lastPathComponent) {
                        Button("Remove…") { removing = project }
                            .buttonStyle(SettingsLinkStyle())
                            .accessibilityLabel("Remove \(project.lastPathComponent)")
                    }
                    .help(project.path)
                }
            }
            .disabled(folder.isCopying)
            .confirmationDialog("Remove “\(removing?.lastPathComponent ?? "")” from AI?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { project in
                Button("Remove", role: .destructive) { folder.removeProject(project) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Only the aliases are removed. Your project files stay in place.")
            }
        }
        SettingsAddButton(title: "Add Project…", action: folder.chooseProject)
            .disabled(folder.isCopying)
        if let error = folder.locationError { SettingsNote(error, isWarning: true) }
    }
}
