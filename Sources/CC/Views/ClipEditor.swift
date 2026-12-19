import SwiftUI

@MainActor
struct ClipEditor: View {
    @ObservedObject var model: ShelfSession
    let item: ShelfItem
    @State private var text = ""
    @State private var image: CGImage?
    @State private var error: String?
    @State private var format = ClipImage.Format.png
    @State private var scale = 100.0
    @State private var generating = false
    @State private var textLoaded = false
    @FocusState private var typing: Bool
    private var isText: Bool { item.kind != .image }
    private var title: String {
        if item.kind == .link { return "URLを編集" }
        if item.kind == .file { return item.displayTitle }
        return isText ? "文章を編集" : "画像を変換"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DetailTitle(title: title,
                        icon: !isText ? "arrow.triangle.2.circlepath" : "pencil", back: model.dismissDetail)
            if isText && textLoaded {
                TextEditor(text: $text)
                    .font(item.kind == .file ? .system(size: 13, design: .monospaced) : ShelfType.body)
                    .clipEditorStyle().accessibilityLabel(title)
                    .focused($typing)
                    .onAppear { typing = !model.showsSettings }
                Text("\(text.count)字").foregroundStyle(.secondary)
            } else if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                let w = max(1, Int((Double(image.width) * scale / 100).rounded()))
                let h = max(1, Int((Double(image.height) * scale / 100).rounded()))
                Text("\(format.label)   \(w) × \(h)").monospacedDigit().foregroundStyle(.secondary)
                Picker("画像形式", selection: $format) {
                    ForEach(ClipImage.Format.supported, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                HStack {
                    Slider(value: $scale, in: 10...100, step: 5) { Text("倍率") }
                    Text("\(Int(scale))%").monospacedDigit().frame(width: 44)
                }
            } else {
                Spacer()
                if error == nil { ProgressView().frame(maxWidth: .infinity) }
                Spacer()
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.caption)
                if item.url?.isFileURL == true {
                    Button("標準アプリで開く") { model.store.open(item) }
                }
            }
            HStack {
                if item.isManagedFile || item.kind == .file { Text("原本は変更しません").font(ShelfType.note).foregroundStyle(.secondary) }
                Spacer()
                Button(isText ? "履歴に保存" : "コピーを作成") { save() }
                    .buttonStyle(ClipPrimaryButton())
                    .keyboardShortcut("s")
                    .help(isText ? "履歴に保存（⌘S）" : "コピーを作成（⌘S）")
                    .disabled(isText ? text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty :
                        image == nil)
            }
        }
        .disabled(generating)
        .task(id: item.id) {
            if isText {
                do {
                    let loaded = try await Task.detached(priority: .userInitiated) { [item] in
                        try ClipText.load(item)
                    }.value
                    guard !Task.isCancelled else { return }
                    text = loaded
                    textLoaded = true
                } catch { self.error = error.localizedDescription }
                return
            }
            do { image = try await Task.detached { [item] in try ClipImage.load(item) }.value }
            catch { self.error = "この画像は編集できません。" }
        }
    }

    private func save() {
        if isText {
            // TextEditor publishes Japanese input only after the composition is committed.
            let editor = NSApp.keyWindow?.firstResponder as? NSTextView
            let value = typing && editor?.hasMarkedText() == true ? editor?.string ?? text : text
            model.finishEditing(ClipText.edited(value, from: item))
            return
        }
        guard let image else { return }
        generating = true
        Task {
            defer { generating = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) { [format, scale] in
                    try ClipImage.render(image, format: format, percent: scale, strokes: [])
                }.value
                guard model.preview?.id == item.id, model.detail == .convert else { return }
                let stem = (item.displayTitle as NSString).deletingPathExtension
                model.finishEditing(.picture(data, format.rawValue), title: "\(stem) - コピー.\(format.rawValue)")
            } catch { self.error = "画像を書き出せませんでした。" }
        }
    }
}

extension View {
    func clipEditorStyle() -> some View {
        font(.system(size: 14)).scrollContentBackground(.hidden).padding(7)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.10)))
    }
}
