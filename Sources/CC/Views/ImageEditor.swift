import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ImageEditor: View {
    @ObservedObject var model: ShelfSession
    let item: ShelfItem
    @State private var image: CGImage?
    @State private var mosaic: CGImage?
    @State private var markup = ImageMarkup()
    @State private var undo: [ImageMarkup] = []
    @State private var redo: [ImageMarkup] = []
    @State private var tool = MarkupTool.select
    @State private var color = InkPalette.colors[0]
    @State private var weight = InkStroke.Weight.medium
    @State private var selected: Int?
    @State private var zoom: CGFloat?
    @State private var textPoint: CGPoint?
    @State private var text = ""
    @FocusState private var enteringText: Bool
    @FocusState private var finishFocused: Bool
    @State private var rendered: ShelfItem?
    @State private var error: String?
    @State private var saving = false
    private var edited: Bool { markup != ImageMarkup() }
    private var output: ShelfItem? { edited ? rendered : item }
    private var name: String { (item.displayTitle as NSString).deletingPathExtension + " - コピー.png" }

    var body: some View {
        VStack(spacing: 8) {
            GlassEffectContainer(spacing: 4) { header }
            if let image {
                MarkupCanvas(image: image, mosaic: mosaic, markup: markup, tool: $tool, color: color, weight: weight,
                             zoom: zoom, selected: $selected, commit: commit, enterText: enterText)
                    .task(id: markup) { await prepareExport(image, edits: markup) }
                    .overlay { if textPoint != nil { labelEntry } }
            } else {
                Spacer()
                if error == nil { ProgressView() }
                Spacer()
            }
            GlassEffectContainer(spacing: 4) { footer }
        }
        .padding(10)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.86))
        .buttonStyle(.plain)
        .disabled(saving)
        .onChange(of: tool) { _, value in
            selected = nil
            textPoint = nil
            if value == .crop { zoom = nil }
        }
        .onDeleteCommand { if !enteringText { deleteSelected() } }
        .task(id: item.id) {
            do {
                let result = try await Task.detached(priority: .userInitiated) { [item] in
                    let original = try ClipImage.load(item)
                    return (original, ClipImage.mosaic(original))
                }.value
                image = result.0
                mosaic = result.1
            } catch { self.error = "この画像は編集できません。" }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: finish) {
                HStack(spacing: 6) {
                    Text("完了").font(ShelfType.section)
                    Image(systemName: "checkmark")
                }.padding(.horizontal, 12).frame(height: 38).shelfCapsule()
            }
            .focused($finishFocused).focusEffectDisabled()
            .shelfFocusRing(finishFocused)
            .keyboardShortcut(.cancelAction)
            .help(edited ? "編集したコピーを履歴に残す" : "戻る")
            .disabled(edited && rendered == nil)
            Spacer(minLength: 0)
            MarkupTools(tool: $tool, color: $color, weight: $weight, sample: pickColor)
                .disabled(image == nil || textPoint != nil)
            Spacer(minLength: 0)
            Button { tool = tool == .crop ? .select : .crop } label: {
                Image(systemName: "crop").frame(width: 38, height: 38)
                    .foregroundStyle(tool == .crop ? Color.ccOnAccent : .primary)
                    .shelfCapsule(tint: tool == .crop ? .ccAccent : nil)
            }.help("切り抜き").accessibilityLabel("切り抜き")
            HStack(spacing: 0) {
                Button(action: saveFile) {
                    Image(systemName: "square.and.arrow.down").frame(width: 36, height: 38).contentShape(Rectangle())
                }.help("PNGを保存…").accessibilityLabel("PNGを保存").keyboardShortcut("s")
                    .disabled(output == nil || image == nil)
                Menu {
                    Button("コピー", systemImage: "doc.on.doc") { if let output { model.copy([output]) } }
                        .keyboardShortcut("c").disabled(output == nil)
                    Button("やり直す", systemImage: "arrow.uturn.forward", action: redoChange)
                        .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(redo.isEmpty)
                    Button("選択した注釈を削除", systemImage: "trash", action: deleteSelected).disabled(selected == nil)
                    Divider()
                    Button("編集を破棄して戻る", role: .destructive, action: model.dismissDetail)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 36, height: 38).contentShape(Rectangle())
                }.menuStyle(.button).menuIndicator(.hidden).accessibilityLabel("編集のその他の操作")
            }.padding(.horizontal, 2).shelfCapsule()
        }.font(.system(size: 16, weight: .medium))
            .background { WindowMoveBackground() }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Menu {
                Button("全体を表示") { zoom = nil }
                ForEach([25, 50, 100, 150, 200, 400], id: \.self) { percent in
                    Button("\(percent)%") { zoom = CGFloat(percent) / 100 }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(zoom.map { "\(Int($0 * 100))%" } ?? "全体").monospacedDigit()
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                }.padding(.horizontal, 14).frame(height: 34).shelfCapsule()
            }.menuStyle(.button).menuIndicator(.hidden).accessibilityLabel("表示倍率")
            if edited || !redo.isEmpty {
                HStack(spacing: 0) {
                    Button(action: undoChange) {
                        Image(systemName: "arrow.uturn.backward").frame(width: 34, height: 34)
                    }.keyboardShortcut("z").disabled(undo.isEmpty).help("元に戻す（⌘Z）")
                    Button(action: redoChange) {
                        Image(systemName: "arrow.uturn.forward").frame(width: 34, height: 34)
                    }.disabled(redo.isEmpty).help("やり直す")
                }.shelfCapsule()
            }
            Spacer(minLength: 0)
            if let error { Text(error).font(ShelfType.note).foregroundStyle(.red) }
            else if let notice = model.notice { Text(notice).font(ShelfType.note) }
            else if tool == .crop { Text("残したい範囲をドラッグ").font(ShelfType.note) }
            else if case .draw(let ink) = tool, ink.hasText { Text("文字を置く位置をクリック").font(ShelfType.note) }
            else if let image, edited {
                let area = markup.region(in: image)
                Text("\(Int(area.width)) × \(Int(area.height)) px").font(ShelfType.note).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let output {
                Label("ドラッグ", systemImage: "photo").labelStyle(ShelfLabelStyle())
                    .padding(.horizontal, 13).frame(height: 34).shelfCapsule()
                    .overlay { MaterialDragSource(item: output) }
                    .help("画像をほかのアプリにドラッグ")
            } else if error == nil { ProgressView().controlSize(.small).frame(width: 90) }
        }.font(ShelfType.action)
    }

    private var labelEntry: some View {
        HStack {
            TextField("画像に入れる文字", text: $text).textFieldStyle(.roundedBorder).focused($enteringText)
                .onSubmit(addText)
            Button("取消") { textPoint = nil }
            Button("追加", action: addText).buttonStyle(ClipPrimaryButton()).disabled(text.isEmpty)
        }
        .padding(12).frame(maxWidth: 330).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.2), radius: 12)
        .onAppear { enteringText = true }
    }

    private func enterText(_ origin: CGPoint) {
        textPoint = origin
        text = ""
        enteringText = true
    }

    private func addText() {
        guard let point = textPoint, case .draw(let ink) = tool, !text.isEmpty else { return }
        var next = markup
        next.strokes.append(InkStroke(tool: ink, color: color, points: [point], weight: weight, text: text))
        commit(next)
        textPoint = nil
        tool = .select
    }

    private func pickColor() {
        model.isChoosing = true
        model.colorSampler.show { value in
            Task { @MainActor in
                model.isChoosing = false
                guard let rgb = value?.usingColorSpace(.sRGB) else { return }
                color = ClipColor(rgb.redComponent * 255, rgb.greenComponent * 255, rgb.blueComponent * 255)
            }
        }
    }

    private func commit(_ next: ImageMarkup) {
        guard next != markup else { return }
        undo.append(markup)
        if undo.count > 100 { undo.removeFirst() }
        redo.removeAll()
        apply(next)
    }

    private func apply(_ next: ImageMarkup) {
        rendered = nil
        error = nil
        markup = next
    }

    private func undoChange() {
        guard let previous = undo.popLast() else { return }
        redo.append(markup)
        selected = nil
        apply(previous)
    }

    private func redoChange() {
        guard let next = redo.popLast() else { return }
        undo.append(markup)
        selected = nil
        apply(next)
    }

    private func deleteSelected() {
        guard let selected, markup.strokes.indices.contains(selected) else { return }
        var next = markup
        next.strokes.remove(at: selected)
        self.selected = nil
        commit(next)
    }

    private func prepareExport(_ image: CGImage, edits: ImageMarkup) async {
        guard edits != ImageMarkup() else { return }
        do {
            try await Task.sleep(for: .milliseconds(90))
            let data = try await renderer.png(image, edits: edits)
            guard !Task.isCancelled, markup == edits else { return }
            var copy = ShelfItem(clipboard: .picture(data, "png"))
            copy.title = name
            rendered = copy
        } catch {
            if !Task.isCancelled { self.error = "画像を書き出せませんでした。" }
        }
    }

    private func finish() {
        if textPoint != nil { textPoint = nil; return }
        if !edited { model.dismissDetail(); return }
        guard let payload = rendered?.clipboardPayload else { return }
        model.showHistory(payload, title: name)
    }

    private func saveFile() {
        guard let image else { return }
        model.isChoosing = true
        defer { model.isChoosing = false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = name
        panel.level = .popUpMenu
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.resolvingSymlinksInPath() != item.url?.resolvingSymlinksInPath() else {
            error = "原本と別の名前で保存してください。"
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                let data: Data
                if let copy = rendered?.clipboardImage { data = copy.data }
                else { data = try await renderer.png(image, edits: markup) }
                try await Task.detached { try data.write(to: url, options: .atomic) }.value
                error = nil
                model.announce("PNGを保存しました")
            } catch { self.error = "PNGを保存できませんでした。" }
        }
    }
}

// Serialize large exports so rapid successive strokes cannot allocate multiple full-size buffers at once.
private actor ImageRendererQueue {
    func png(_ image: CGImage, edits: ImageMarkup) throws -> Data {
        try Task.checkCancellation()
        return try edits.rendered(image)
    }
}

private let renderer = ImageRendererQueue()
