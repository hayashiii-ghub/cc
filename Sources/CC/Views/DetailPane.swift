import SwiftUI
import CCCore

@MainActor
struct DetailTitle: View {
    let title: String
    let icon: String
    var back: (() -> Void)?
    var body: some View {
        HStack {
            Label(title, systemImage: icon).labelStyle(ShelfLabelStyle()).font(ShelfType.title).lineLimit(1)
            Spacer(minLength: 4)
            if let back {
                Button(action: back) {
                    Image(systemName: "xmark")
                        .shelfIcon("戻る", help: "戻る（Esc）")
                }.buttonStyle(ClipIconButton())
            }
        }.frame(minHeight: 32)
    }
}

@MainActor
struct RequestDragHandle: View {
    let reference: String

    var body: some View {
        Label("依頼をドラッグ", systemImage: "circle.grid.3x3.fill")
            .labelStyle(ShelfLabelStyle()).font(ShelfType.note.weight(.medium))
            .imageScale(.small).padding(.horizontal, 8).frame(height: 28)
            .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 9))
            .fixedSize()
            .overlay { MaterialDragSource(item: ShelfItem(clipboard: .text(reference))) }
            .help("このMacのAIの入力欄にドラッグすると、保存した指示と元の素材を読み込むための依頼文が入ります")
    }
}

@MainActor
struct DetailPane: View {
    @ObservedObject var model: ShelfSession
    @ViewBuilder var body: some View {
        switch model.detail {
        case .compose: ComposerView(model: model, composer: model.composer)
        case .templates: TemplateEditor(model: model)
        case .edit, .convert:
            if let item = model.preview {
                ClipEditor(model: model, item: item).id(item.id)
            } else { DetailTitle(title: "項目がありません", icon: "doc", back: model.dismissDetail) }
        case .shortcuts:
            VStack {
                DetailTitle(title: "キー操作", icon: "keyboard", back: model.dismissDetail)
                ScrollViewReader { reader in
                    PanelScrollView { ShelfKeyGuide() }
                        .onChange(of: model.keySection) { _, section in reader.scrollTo(section, anchor: .top) }
                }
            }
        case .preview:
            if model.selection.count > 1 { BatchPreview(model: model) }
            else if let item = model.preview { ItemDetail(model: model, item: item).id(item.id) }
        }
    }
}

@MainActor
private struct BatchPreview: View {
    @ObservedObject var model: ShelfSession
    var body: some View {
        VStack(spacing: 10) {
            DetailTitle(title: "貼り付け順", icon: "list.number", back: model.clearSelection)
            ScrollView {
                ForEach(Array(model.selection.enumerated()), id: \.element.id) { index, row in
                    let item = model.material(for: row)
                    HStack(spacing: 5) {
                        Text("\(index+1)").font(.caption.bold()).foregroundStyle(Color.ccOnAccent)
                            .frame(width: 21, height: 21).background(Color.ccAccent, in: Circle())
                        if item.kind == .image { ShelfItemPreview(item: item, size: 36) }
                        Text(verbatim: item.displayTitle).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        Button { model.reorder(index, by: -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(index == 0).help("\(index+1)番目を上へ")
                        Button { model.reorder(index, by: 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(index + 1 == model.order.count).help("\(index+1)番目を下へ")
                        Button { model.toggle(row.id) } label: { Image(systemName: "xmark") }.help("外す")
                    }.buttonStyle(ClipIconButton(size: 26)).padding(.horizontal, 6).frame(minHeight: 43)
                    Divider()
                }
            }
            HStack {
                Button("AIに渡す") { model.handoff(model.targets) }
                    .buttonStyle(ClipSecondaryButton()).help("AIに渡す（⌘↩）")
                Spacer()
                PasteButtonView(model: model, items: model.targets)
            }.controlSize(.large)
        }
    }
}

@MainActor
private struct PasteButtonView: View {
    @ObservedObject var model: ShelfSession
    let items: [ShelfItem]
    var body: some View {
        let singleShelfItem = model.tab == .shelf && items.count == 1
        let destination = singleShelfItem || model.prefersPaste ? model.directPaste.destination : nil
        let title = destination == nil ? "コピー" : "貼り付け"
        Button {
            if singleShelfItem { model.pasteToApp(items) }
            else { model.activate(items) }
        } label: {
            HStack(spacing: 5) {
                Text((items.count > 1 ? "\(items.count)件を" : "") + title)
                if !singleShelfItem { Image(systemName: "return").font(ShelfType.metadata) }
            }
        }
        .buttonStyle(ClipPrimaryButton())
        .help(destination.map { "\($0) に貼り付け" } ?? "コピーして、目的のアプリで ⌘V")
    }
}

@MainActor
private struct ItemDetail: View {
    @ObservedObject var model: ShelfSession
    let item: ShelfItem
    @AppStorage("cc.ocr") private var ocr = true
    @AppStorage("cc.sourceIcons") private var sources = true
    @State private var extracted = ""
    @State private var adjusted: ClipColor?
    @State private var format = ClipColor.Format.hex
    @State private var image: CGImage?
    @State private var size = ""
    @State private var fileSize = ""
    @State private var showingInput = false
    private var color: ClipColor? { adjusted ?? item.clipColor }
    private var output: ShelfItem { model.targets.first ?? item }
    private var request: ShelfItem? { model.results.header(for: model.focused ?? item) }
    private var options: [ShelfItem] { model.variants }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let request {
                HStack(spacing: 4) {
                    DetailTitle(title: request.title, icon: "arrow.down.left")
                        .minimumScaleFactor(0.88).help(request.title)
                    RequestDragHandle(reference: HandoffComposer.reference(for: request.id))
                    Button { model.copyRequest(request.id) } label: {
                        Image(systemName: "doc.on.doc").shelfIcon("依頼文をコピー", help: "依頼文をコピー（⌘⇧C）")
                    }.buttonStyle(ClipIconButton()).foregroundStyle(Color.ccAccent)
                }
            }
            if !options.isEmpty { variants }
            PanelScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    material
                    if let request {
                        DisclosureGroup("渡したもの", isExpanded: $showingInput) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: request.text ?? "").textSelection(.enabled)
                                ForEach(options.filter { $0.handoff?.role == .input }) { input in
                                    Button { model.chooseVariant(input.id) } label: {
                                        Label(input.title, systemImage: "paperclip").lineLimit(1)
                                    }.buttonStyle(ClipLinkButton())
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        }.font(ShelfType.note).padding(10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if item.originApp != nil || item.source != "human" || item.kind == .text || request != nil ||
                model.expanded || !size.isEmpty {
                HStack(spacing: 6) {
                    if sources, item.originApp == ShelfTransfer.sourceID {
                        ShelfWordmark(width: 24)
                    } else {
                        if sources && item.originApp != nil { SourceIcon(item: item, showApp: sources) }
                        if item.originApp != nil || item.source != "human" { Text(verbatim: sourceName).lineLimit(1) }
                    }
                    Spacer()
                    if let text = item.text, item.kind == .text { Text("\(text.count)字") }
                    if !size.isEmpty && !model.expanded { Text(verbatim: size) }
                    if request != nil || model.expanded { Text(item.createdAt, style: .time) }
                }.font(ShelfType.metadata).foregroundStyle(.secondary)
            }
            Divider()
            actions
        }
        .onChange(of: color?.string(format)) { _, text in
            guard let text, text != item.text else { model.colorOutput = nil; return }
            model.colorOutput = (item.id, ShelfItem(clipboard: .text(text)))
        }
        .onDisappear {
            if model.colorOutput?.source == item.id { model.colorOutput = nil }
        }
        .task(id: ocr) {
            guard item.kind == .image else { return }
            let (result, dimensions, bytes) = await Task.detached(priority: .userInitiated) { [item] in
                let bytes = item.clipboardImage?.data.count ?? (try? item.url?.resourceValues(forKeys: [.fileSizeKey]).fileSize)
                return (try? ClipImage.load(item, maxPixels: 1536), ClipImage.dimensions(item), bytes)
            }.value
            guard !Task.isCancelled else { return }
            image = result
            if let bytes { fileSize = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
            if let pixels = dimensions {
                let ext = item.clipboardImage?.fileExtension ?? item.url?.pathExtension ?? ""
                size = "\(ext.uppercased()) · \(pixels.width) × \(pixels.height)"
            }
            if ocr && item.clipboardImage == nil { extracted = await ClipImage.text(in: item) }
        }
    }

    private var sourceName: String {
        if let tag = item.handoff, tag.role == .input { return "元の素材 \(tag.label)" }
        if let id = item.originApp, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return url.deletingPathExtension().lastPathComponent
        }
        if item.source == "human" { return item.note ?? "このMac" }
        return CCSource.displayName(for: item.source)
    }

    private var variants: some View {
        let items = options
        let firstReply = items.firstIndex { $0.handoff?.role == .reply } ?? items.count
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, variant in
                        let label: String = switch variant.handoff?.role {
                        case .request: "依頼文"
                        case .input: "元の素材 \(variant.note ?? "")"
                        case .reply: "案 \(index - firstReply + 1)"
                        case nil: variant.id == model.editedCopyID ? "編集後" : "元の素材"
                        }
                        Button {
                            model.chooseVariant(variant.id)
                        } label: {
                            Text(verbatim: label)
                                .font(ShelfType.note.weight(.semibold)).padding(.horizontal, 11).frame(height: 26)
                                .background(item.id == variant.id ? Color.ccAccent.opacity(0.17) : Color.primary.opacity(0.05), in: Capsule())
                        }.buttonStyle(.plain).foregroundStyle(item.id == variant.id ? Color.ccAccent : .primary)
                            .help("\(variant.title)（⌥← →）").id(variant.id)
                            .accessibilityAddTraits(item.id == variant.id ? .isSelected : [])
                    }
                }
            }
            .onChange(of: item.id, initial: true) { _, id in reader.scrollTo(id, anchor: .center) }
        }
    }

    @ViewBuilder private var material: some View {
        if let color { colorView(color) }
        else if item.kind == .image {
            if let image {
                let aspect = CGFloat(image.width) / CGFloat(image.height)
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .frame(maxWidth: (model.expanded ? 380 : 222) * aspect)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay { MaterialDragSource(item: item) }
                    .help("画像をドラッグ")
                    .frame(maxWidth: .infinity)
            } else {
                ShelfItemPreview(item: item, size: 160).overlay { MaterialDragSource(item: item) }
                    .frame(maxWidth: .infinity)
            }
            if model.expanded && !size.isEmpty {
                Text(verbatim: [size, fileSize].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(ShelfType.action).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            let text = item.recognizedText ?? extracted
            if ocr && !text.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("認識した文字").foregroundStyle(.secondary)
                        Spacer()
                        Button { model.showHistory(.text(text)) } label: { Image(systemName: "text.badge.plus").shelfIcon("文字だけ取り出す") }
                            .buttonStyle(ClipIconButton())
                    }
                    Text(verbatim: text).textSelection(.enabled)
                }.font(ShelfType.note).padding(10)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            }
        } else if item.kind == .text {
            Text(verbatim: item.text ?? item.title).textSelection(.enabled)
                .font(.system(size: 15)).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 13))
        } else {
            if item.kind == .link {
                Label(item.displayTitle, systemImage: "globe").font(.headline).lineLimit(2)
                if !item.detail.isEmpty && item.detail != item.title {
                    Text(verbatim: item.detail).font(.system(size: 15, weight: .semibold)).lineLimit(3)
                }
                Text(verbatim: item.url?.absoluteString.removingPercentEncoding ?? item.title)
                    .foregroundStyle(Color.ccAccent).textSelection(.enabled)
            } else {
                ShelfItemPreview(item: item, size: 192).overlay { MaterialDragSource(item: item) }
                    .frame(maxWidth: .infinity)
                Text(verbatim: item.displayTitle).font(.headline).textSelection(.enabled)
            }
            HStack {
                Button(item.kind == .file && item.canEdit ? "標準アプリで開く" : "開く") { model.store.open(item) }
                    .buttonStyle(ClipSecondaryButton())
                if item.url?.isFileURL == true { Button("Finderで表示") { model.store.reveal(item) }.buttonStyle(ClipSecondaryButton()) }
            }
        }
    }

    @ViewBuilder private func colorView(_ color: ClipColor) -> some View {
        RoundedRectangle(cornerRadius: 12).fill(color.swatch).frame(height: model.expanded ? 220 : 112)
        Text(verbatim: color.string(format)).font(.system(size: 15, weight: .semibold, design: .monospaced))
            .textSelection(.enabled)
        Picker("色の形式", selection: $format) {
            ForEach(ClipColor.Format.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
        component("R", \.red)
        component("G", \.green)
        component("B", \.blue)
    }

    private func component(_ title: String, _ key: WritableKeyPath<ClipColor, Double>) -> some View {
        let value = Binding<Double>(get: { color?[keyPath: key] ?? 0 }, set: { newValue in
            var fresh = color
            fresh?[keyPath: key] = newValue
            adjusted = fresh
        })
        return HStack {
            Slider(value: value, in: 0...255, step: 1) { Text(title) }
            Text("\(Int(value.wrappedValue))").monospacedDigit().frame(width: 30)
        }.controlSize(.small)
    }

    private var actions: some View {
        let compact = !model.expanded && request != nil && item.kind == .image
        return HStack(spacing: 5) {
            let pinned = model.library.pin(for: output) != nil
            Button { model.pin([output]) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin").foregroundStyle(pinned ? Color.ccAccent : Color.primary)
            }.buttonStyle(ClipIconButton())
                .accessibilityLabel(pinned ? "ピンを外す" : "ピン留め").help(pinned ? "ピンを外す（⌘P）" : "ピン留め（⌘P）")
            if item.canEdit {
                Button { model.edit(item) } label: {
                    Image(systemName: "pencil")
                }.buttonStyle(ClipIconButton())
                    .accessibilityLabel("編集").help(model.tab == .shelf && item.kind != .link ? "編集（Return・⌘E）" : "編集（⌘E）")
            }
            if item.kind == .image {
                Button("変換") { model.detail = .convert }.help("形式とサイズを変更")
            }
            Spacer(minLength: 0)
            Button(item.handoff?.role == .reply ? "この案で続ける" : "AIに渡す") { model.handoff([output]) }
                .help("この素材で依頼を作る（⌘↩）")
            PasteButtonView(model: model, items: [output])
        }
        .buttonStyle(ClipSecondaryButton(horizontalPadding: compact ? 6 : 10))
        .lineLimit(1).fixedSize(horizontal: false, vertical: true)
    }
}
