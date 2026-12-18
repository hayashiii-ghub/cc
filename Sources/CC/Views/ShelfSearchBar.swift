import SwiftUI

@MainActor
struct ShelfSearchBar: View {
    @ObservedObject var model: ShelfSession
    @FocusState private var searchButtonFocused: Bool
    private let titles: [ShelfSearch.Kind: String] = [
        .all: "すべて", .text: "テキスト", .links: "URL", .images: "画像", .files: "ファイル", .colors: "色"
    ]

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(ShelfType.toolbar).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if model.showsSearch {
                ShelfSearchField(model: model).frame(height: 18)
            } else {
                Button(action: model.startSearch) {
                    Text("検索…").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .focused($searchButtonFocused).focusEffectDisabled()
                .accessibilityLabel("検索").help("検索（⌘F）")
            }
            if model.showsSearch || model.search != ShelfSearch() {
                Button(action: model.endSearch) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.help("検索と絞り込みを解除")
            }
            Menu {
                Picker("種類", selection: $model.search.kind) {
                    ForEach(ShelfSearch.Kind.allCases, id: \.self) { kind in
                        Text(titles[kind] ?? kind.rawValue).tag(kind)
                    }
                }.pickerStyle(.inline)
                if model.tab == .shelf { Toggle("AIからのみ", isOn: $model.search.agentsOnly) }
            } label: {
                HStack(spacing: 4) {
                    if model.search.kind != .all { Text(titles[model.search.kind] ?? "").font(.caption) }
                    Image(systemName: "line.3.horizontal.decrease").font(ShelfType.toolbar)
                }
                .foregroundStyle(model.search.kind != .all || model.search.agentsOnly ? Color.ccAccent : .secondary)
                .frame(minWidth: 26, minHeight: 32).contentShape(Rectangle())
            }.menuStyle(.button).menuIndicator(.hidden).help("種類で絞り込む").accessibilityLabel("種類で絞り込む")
        }
        .font(ShelfType.body)
        .padding(.leading, 12).padding(.trailing, 6).frame(maxWidth: .infinity).frame(height: 34)
        .shelfCapsule()
        .shelfFocusRing(searchButtonFocused || model.searchFocused)
    }
}

// The nonactivating panel needs a native field editor to distinguish text editing
// (including marked text) from shortcuts that act on selected shelf items.
private struct ShelfSearchField: NSViewRepresentable {
    @ObservedObject var model: ShelfSession

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.controlSize = .regular
        field.font = .systemFont(ofSize: 13)
        field.usesSingleLineMode = true
        field.isBordered = false
        field.placeholderString = "検索…"
        field.setAccessibilityLabel("検索")
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != model.search.query, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = model.search.query
        }
        let focus = model.searchFocused && !model.showsSettings && context.environment.isEnabled
        guard context.coordinator.requestedFocus != focus else { return }
        context.coordinator.requestedFocus = focus
        // SwiftUI restores its own focus when the settings buttons disappear.
        RunLoop.main.perform { [weak field, weak model] in
            MainActor.assumeIsolated {
                guard let field, let window = field.window, let model, model.showsSearch,
                      !model.showsSettings, model.searchFocused == focus else { return }
                if model.searchFocused {
                    window.makeFirstResponder(field)
                } else if field.currentEditor() != nil {
                    window.makeFirstResponder(nil)
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: ShelfSession
        var requestedFocus: Bool?

        init(model: ShelfSession) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            model.search.query = field.stringValue
        }

        func controlTextDidBeginEditing(_ notification: Notification) { model.searchFocused = true }
        func controlTextDidEndEditing(_ notification: Notification) { model.searchFocused = false }
    }
}
