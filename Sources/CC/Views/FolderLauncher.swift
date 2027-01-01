import SwiftUI

private struct FolderMark: View {
    let role: BoxFolderIcon.Role?
    let size: CGFloat

    private static let images = Dictionary(uniqueKeysWithValues: [BoxFolderIcon.Role.inbox, .pinned, .ai].map {
        ($0, BoxFolderIcon.artwork(for: $0 == .inbox ? nil : $0) ?? NSWorkspace.shared.icon(for: .folder))
    })

    var body: some View {
        Image(nsImage: role.flatMap { Self.images[$0] } ?? NSWorkspace.shared.icon(for: .folder))
            .resizable().interpolation(.high).frame(width: size, height: size)
            .overlay(alignment: .bottomLeading) {
                if role == nil {
                    Image(systemName: "arrowshape.turn.up.right.fill").font(.system(size: size * 0.3))
                        .foregroundStyle(.black).padding(1).background(.white, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            .accessibilityHidden(true)
    }
}

struct FolderStrip: View {
    let layout: FolderLayout
    var body: some View {
        let count = layout.roles.count + layout.links.count
        HStack(spacing: 3) {
            ForEach(layout.roles, id: \.self) { FolderMark(role: $0, size: 26) }
            ForEach(layout.links.prefix(5 - layout.roles.count)) { _ in FolderMark(role: nil, size: 26) }
            if count > 5 { Text("+\(count - 5)") }
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) folders")
    }
}

struct FolderLauncher: View {
    @ObservedObject var folder: BoxController
    @ObservedObject var updates: AppUpdateController
    @ObservedObject var panel: FinderPanelState
    let close: () -> Void

    var body: some View {
        PanelWorkspace(appName: "cc:", sections: [], title: \String.self, selected: .constant(nil),
                       accent: .ccAccent, onClose: close) {
            CCWordmark(width: 33)
        } toolbar: {
            Button { panel.showsSettings = true } label: {
                Image(systemName: "gearshape")
                    .overlay(alignment: .topTrailing) {
                        if updates.summary != nil {
                            Circle().fill(Color.ccAccent).frame(width: 6, height: 6).offset(x: 3, y: -2)
                        }
                    }
            }
            .keyboardShortcut(",", modifiers: .command)
            .accessibilityLabel("Settings").help("Settings (⌘,)")
        } basics: {
            PreferenceGroup(grouped: false) {
                ForEach(folder.layout.roles, id: \.self) { role in
                    row(role.rawValue, role: role) { folder.openFolder(role, in: $0) }
                }
            }
            if !folder.layout.links.isEmpty {
                PreferenceGroup(grouped: false) {
                    ForEach(folder.layout.links) { link in
                        row(link.name, role: nil) { folder.openLink(link, in: $0) }.help(link.url.path)
                    }
                }
            }
        } rowContent: { _ in EmptyView() } actions: { _ in EmptyView() } detail: { _ in EmptyView() }
    }

    private func row(_ name: String, role: BoxFolderIcon.Role?, action: @escaping (BoxController.OpenMode) -> Void) -> some View {
        let dense = folder.layout.roles.count + folder.layout.links.count > 5
        return Button {
            action(.dedicated)
            close()
        } label: {
            HStack(spacing: 12) {
                FolderMark(role: role, size: dense ? 31 : 36)
                Text(name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if role == .inbox {
                    Group {
                        if folder.isCopying { ProgressView().controlSize(.mini) }
                        else if let note = folder.accessNote { Text(note.rawValue) }
                        else if let count = folder.itemCount { Text("\(count)").monospacedDigit() }
                    }.foregroundStyle(.secondary)
                }
                Image(systemName: "arrow.up.right").font(SettingsStyle.statusSymbol).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 13).frame(minHeight: dense ? 46 : 56).contentShape(Rectangle())
        }
        .buttonStyle(SettingsRowStyle())
        .contextMenu {
            Button("Open in Standard Finder Window") {
                action(.standard)
                close()
            }
        }
        .disabled(folder.isCopying)
        .accessibilityHint("Open in the cc: Finder window")
    }
}

struct FolderSettings: View {
    @ObservedObject var folder: BoxController
    private let iconSize: CGFloat = 29
    @State private var editor: FolderLayout.Link?
    @State private var name = ""
    @State private var removing: FolderLayout.Link?

    private var compact: Bool { folder.layout.links.count >= 3 }

    var body: some View {
        PreferenceGroup {
            HStack {
                FolderMark(role: .inbox, size: iconSize)
                Text("Inbox")
                Spacer()
                Text("Always shown").font(SettingsStyle.note).foregroundStyle(.secondary)
            }.padding(.horizontal, 13).frame(minHeight: compact ? 40 : 44)
            visibility(.pinned, \.pinned)
            visibility(.ai, \.ai)
        }.disabled(folder.isCopying)

        if folder.layout.links.isEmpty {
            SettingsAddButton(title: "Add Folder…", action: folder.chooseLinkedFolder)
                .disabled(folder.isCopying)
        } else {
            HStack {
                Text("Linked Folders").font(SettingsStyle.heading).foregroundStyle(.secondary)
                Spacer()
                Button(action: folder.chooseLinkedFolder) { Label("Add Folder…", systemImage: "plus") }
                    .buttonStyle(SettingsLinkStyle()).disabled(folder.isCopying)
            }.padding(.horizontal, 13).frame(minHeight: compact ? 24 : 30)
            PreferenceGroup {
                ForEach(folder.layout.links) { link in
                    linkRow(link)
                }
            }
            .disabled(folder.isCopying)
            .alert("Rename Link", isPresented: Binding(get: { editor != nil }, set: { if !$0 { editor = nil } }),
                   presenting: editor) { link in
                TextField("Name", text: $name)
                Button("Rename") {
                    let label = trimmedName
                    folder.changeLayout { layout in
                        if let i = layout.links.firstIndex(of: link) { layout.links[i].name = label }
                    }
                }
                .disabled(trimmedName.isEmpty || trimmedName == link.name)
                Button("Cancel", role: .cancel) {}
            } message: { link in
                Text("The folder at \((link.url.path as NSString).abbreviatingWithTildeInPath) keeps its name.")
            }
            .confirmationDialog("Remove link “\(removing?.name ?? "")”?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { link in
                Button("Remove Link", role: .destructive) {
                    folder.changeLayout { $0.links.removeAll { $0 == link } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { link in
                Text("\((link.url.path as NSString).abbreviatingWithTildeInPath) and its files stay in place.")
            }
        }
        if let error = folder.layoutError ?? folder.aiConflict?.message { SettingsNote(error, isWarning: true) }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func visibility(_ role: BoxFolderIcon.Role, _ key: WritableKeyPath<FolderLayout, Bool>) -> some View {
        HStack {
            FolderMark(role: role, size: iconSize)
            Text(role.rawValue)
            Spacer()
            Toggle(role.rawValue, isOn: Binding(get: { folder.layout[keyPath: key] }, set: { enabled in
                folder.changeLayout { $0[keyPath: key] = enabled }
            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }.padding(.horizontal, 13).frame(minHeight: compact ? 40 : 44)
    }

    private func linkRow(_ link: FolderLayout.Link) -> some View {
        HStack(spacing: 8) {
            Button {
                name = link.name
                editor = link
            } label: {
                HStack {
                    FolderMark(role: nil, size: iconSize)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(link.name)
                        Text((link.url.path as NSString).abbreviatingWithTildeInPath)
                            .font(SettingsStyle.note).foregroundStyle(.secondary)
                    }.lineLimit(1).truncationMode(.middle)
                    Spacer()
                    SettingsEditIndicator()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(link.url.path)
                .accessibilityLabel("Rename link “\(link.name)”")
            ForEach([-1, 1], id: \.self) { offset in
                let i = folder.layout.links.firstIndex(of: link) ?? -1
                Button {
                    folder.changeLayout { layout in
                        guard let index = layout.links.firstIndex(of: link), layout.links.indices.contains(index + offset) else { return }
                        layout.links.swapAt(index, index + offset)
                    }
                } label: {
                    Image(systemName: offset < 0 ? "arrow.up" : "arrow.down").frame(width: 22, height: 30)
                }
                .buttonStyle(.plain).disabled(!folder.layout.links.indices.contains(i + offset))
                .accessibilityLabel(offset < 0 ? "Move \(link.name) up" : "Move \(link.name) down")
            }
            Button { removing = link } label: {
                Image(systemName: "minus.circle").frame(width: 22, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help("Remove Link…").accessibilityLabel("Remove link “\(link.name)”")
        }.padding(.horizontal, 13).frame(minHeight: compact ? 44 : 52)
    }
}
