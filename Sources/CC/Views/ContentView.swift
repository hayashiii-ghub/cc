import AppKit
import SwiftUI

@MainActor
struct ContentView: View {
    @ObservedObject var model: ShelfSession
    private var store: ShelfStore { model.store }
    @Environment(\.colorScheme) private var scheme
    private var actionBlue: Color {
        scheme == .dark ? Color(red: 0.48, green: 0.78, blue: 1) : Color(red: 0.0, green: 0.30, blue: 0.65)
    }
    private let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header.disabled(store.pendingRemoval != nil)
            if let error = store.storageError {
                ShelfStorageErrorView(message: error, onRetry: store.refresh)
            } else if !model.visible.isEmpty {
                separator
                ShelfContentView(model: model).disabled(store.pendingRemoval != nil)
            }
            if model.hasFooter {
                separator
                ActionBar(model: model).frame(height: ShelfLayout.footerHeight - 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .glassEffect(.regular, in: shape)
        .overlay {
            shape.fill(Color.blue.opacity(model.isTargeted ? 0.09 : 0))
                .overlay(
                    shape.strokeBorder(
                        model.isTargeted ? Color.blue : Color.primary.opacity(0.09),
                        lineWidth: model.isTargeted ? 2 : 0.5)
                )
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.isTargeted)
        .clipShape(shape)
    }

    private var separator: some View {
        Rectangle().fill(.primary.opacity(0.09)).frame(height: 1).padding(.horizontal, 12)
    }

    private var header: some View {
        HStack(spacing: 7) {
            if let logo = ShelfWordmark(
                punctuationWidth: 6.2,
                light: Color(red: 0.12, green: 0.42, blue: 0.83),
                dark: Color(red: 0.49, green: 0.72, blue: 1))
            {
                logo.frame(width: 38).accessibilityLabel("cc:")
            } else {
                Text("cc:").font(.system(size: 21, weight: .bold, design: .rounded))
            }
            if !store.unreadItemIDs.isEmpty {
                Circle().fill(.blue).frame(width: 5, height: 5).accessibilityLabel("New items")
            }
            if store.isImporting || store.isExporting {
                ProgressView().controlSize(.mini).accessibilityLabel("Adding items")
            } else if !model.visible.isEmpty {
                Text("\(model.visible.count)").font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit().foregroundStyle(.primary.opacity(0.7))
                    .accessibilityLabel("\(model.visible.count) items")
            }
            Spacer(minLength: 2)
            Button(action: model.paste) {
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.clipboard")
                    Text("Paste")
                    Text("⌘V").font(.system(size: 11, weight: .medium)).opacity(0.85)
                }
                .foregroundStyle(actionBlue)
                .glassControlLabel(width: 107, tint: .blue.opacity(0.15))
            }
            .disabled(model.busy)
            .help("Paste files, images, links or text (⌘V)")
            .accessibilityLabel("Paste")
            Button(action: model.chooseFiles) {
                Label("Files…", systemImage: "folder.badge.plus")
                    .labelStyle(ShelfLabelStyle())
                    .glassControlLabel(width: 84)
            }
            .disabled(model.busy)
            .help("Add files or folders (⌘O)")
            .accessibilityLabel("Add Files")
            Menu {
                Button(
                    store.showsIcons ? "Show as List" : "Show as Icons",
                    systemImage: store.showsIcons ? "list.bullet" : "square.grid.2x2"
                ) {
                    store.showsIcons.toggle()
                }
                Toggle("Keep Open", systemImage: "pin", isOn: $model.staysOpen)
                if !model.visible.isEmpty {
                    Divider()
                    Button("Select All", systemImage: "checkmark.circle", action: model.selectAll)
                    if !model.selected.isEmpty {
                        Button("Deselect All", action: model.clearSelection)
                    }
                    Button("Copy All to Folder…", systemImage: "folder", action: model.exportAll)
                        .disabled(model.busy)
                }
                Divider()
                Button("Settings…", systemImage: "gearshape", action: model.showSettings)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).glassControlLabel(width: 32)
            }
            .menuStyle(.button).menuIndicator(.hidden)
            .accessibilityLabel("Shelf Options").help("Shelf Options")
        }
        .buttonStyle(.plain)
        .padding(.leading, 16).padding(.trailing, 10)
        .frame(height: ShelfLayout.headerHeight)
        .contentShape(Rectangle())
        .onTapGesture { model.clearSelection() }
    }
}

struct ShelfLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            configuration.title
        }
    }
}

private struct ShelfWordmark: View {
    @Environment(\.colorScheme) private var scheme
    let punctuationWidth: CGFloat
    let light: Color
    let dark: Color

    private static let image = Bundle.main.url(forResource: "SettingsWordmark", withExtension: "svg")
        .flatMap { url -> NSImage? in
            guard let image = NSImage(contentsOf: url) else { return nil }
            image.size = NSSize(width: 71, height: 70)
            return image
        }

    init?(punctuationWidth: CGFloat, light: Color, dark: Color) {
        guard Self.image != nil else { return nil }
        self.punctuationWidth = punctuationWidth
        self.light = light
        self.dark = dark
    }

    var body: some View {
        if let image = Self.image {
            // The color boundary falls in the gap before the punctuation.
            HStack(spacing: 0) {
                Color.primary
                (scheme == .dark ? dark : light).frame(width: punctuationWidth)
            }
            .frame(width: 35.5, height: 35)
            .mask(Image(nsImage: image).resizable())
            .padding(.leading, 1.5)
        }
    }
}
