import SwiftUI

@MainActor
struct ComposerView: View {
    @ObservedObject var model: ShelfSession
    @ObservedObject var composer: HandoffComposer
    @AppStorage("cc.rex") private var rex = true
    @State private var confirmPlacement = false
    @FocusState private var instructionFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if composer.choosingDestination {
                targets
            } else if let reference = composer.reference {
                receipt(reference)
            } else {
                DetailTitle(title: "AIに渡す", icon: "arrow.up.right", back: model.dismissDetail)
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        if rex {
                            Button {
                                composer.choosingDestination = true
                                Task { await composer.discover() }
                            } label: {
                                HStack {
                                    Image(systemName: composer.destination == nil ? "doc.on.clipboard" : "terminal")
                                    Text(composer.destination?.name ?? "自分で貼り付ける").font(ShelfType.action).lineLimit(2)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down").font(ShelfType.note)
                                }.padding(10).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).accessibilityLabel("宛先を変更")
                        }
                        HStack(spacing: 7) {
                            Text("今回だけ").font(ShelfType.section)
                            if !composer.picking && !composer.draft.items.isEmpty {
                                Text("\(composer.draft.items.count)件").font(ShelfType.note).monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if composer.picking {
                                KeyCaps(keys: ["↑↓"])
                                Text("移動").font(ShelfType.note)
                                KeyCaps(keys: ["Return"]).padding(.leading, 6)
                                Text("選択").font(ShelfType.note)
                            } else {
                                Button {
                                    composer.picking = true
                                } label: {
                                    Label("一覧から追加", systemImage: "paperclip")
                                }.labelStyle(ShelfLabelStyle()).buttonStyle(ClipLinkButton()).font(ShelfType.action)
                                    .help("一覧をクリックで追加・解除。キーボードで選ぶ（⌘⇧A）")
                            }
                        }.padding(.top, 5)
                        attachments
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $composer.draft.text)
                                .focused($instructionFocused)
                                .clipEditorStyle().frame(height: 88)
                                .accessibilityLabel("今回の指示")
                                .disabled(composer.picking)
                                .task(id: composer.picking) {
                                    // The panel assigns focus to the first button on the initial layout pass.
                                    await Task.yield()
                                    guard !Task.isCancelled, !model.showsSettings else { return }
                                    instructionFocused = !composer.picking
                                }
                            // The binding stays empty while the IME is composing the first word.
                            if !instructionFocused && composer.draft.text.isEmpty {
                                Text("指示を入力…").font(.system(size: 14))
                                    .foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 8).allowsHitTesting(false)
                            }
                        }
                        HStack {
                            Text("いつもの").font(ShelfType.section)
                            Spacer()
                            Button {
                                composer.editingTemplates = true
                                composer.picking = false
                                model.detail = .templates
                            } label: {
                                let empty = composer.templates.isEmpty
                                Label(empty ? "指示を登録" : "編集", systemImage: empty ? "plus" : "pencil")
                            }.labelStyle(ShelfLabelStyle()).buttonStyle(ClipLinkButton()).font(ShelfType.action)
                        }.padding(.top, 5)
                        ForEach(composer.templates) { rule in
                            let selected = composer.draft.templates.contains(rule.id)
                            Button {
                                if selected { composer.draft.templates.removeAll { $0 == rule.id } }
                                else { composer.draft.templates.append(rule.id) }
                            } label: {
                                Label(rule.name, systemImage: selected ? "checkmark.circle.fill" : "circle")
                                    .lineLimit(1).foregroundStyle(selected ? Color.ccAccent : Color.primary)
                            }.buttonStyle(.plain)
                            if selected { Text(verbatim: rule.text).font(ShelfType.note).foregroundStyle(.secondary).padding(.leading, 22) }
                        }
                    }.padding(2)
                }
                errorMessage
                Divider()
                HStack {
                    Button("下書きを破棄") { composer.discard() }.buttonStyle(.plain).font(ShelfType.note)
                        .disabled(composer.picking)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("保存して依頼文をコピー") { model.saveRequest() }
                        .buttonStyle(ClipPrimaryButton()).disabled(!composer.draft.canPrepare || composer.picking)
                        .help("依頼をこのMacに保存して依頼文をコピー（⌘S）")
                }
                Text("AIには自動送信されません。")
                    .font(ShelfType.note).foregroundStyle(.secondary)
                    .help("保存した指示と素材は、このMacのAI用CLIから読めます。")
            }
        }
        .disabled(composer.saving)
        .overlay { if composer.saving { ProgressView().controlSize(.small) } }
    }

    @ViewBuilder private var errorMessage: some View {
        if let error = composer.error { Text(error).foregroundStyle(.red).font(.caption).lineLimit(3) }
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: 10) {
            DetailTitle(title: "渡す相手", icon: "arrow.up.right") { composer.choosingDestination = false }
            Button("自分で貼り付ける") { composer.switchTo(nil); composer.choosingDestination = false }
                .buttonStyle(ClipSecondaryButton())
            HStack {
                Text("Rex の候補").font(.headline)
                Spacer()
                if composer.loading { ProgressView().controlSize(.small) }
                else {
                    Button { Task { await composer.discover() } } label: {
                        Image(systemName: "arrow.clockwise").shelfIcon("Rexの候補を更新")
                    }.buttonStyle(ClipIconButton())
                }
            }
            Text("ペイン名と末尾のIDで区別します。会話の内容は確認しません。")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                if !composer.loading && composer.routes.isEmpty {
                    Text("使用できるAIが見つかりません").foregroundStyle(.secondary).padding()
                }
                ForEach(composer.routes) { target in
                    Button {
                        composer.switchTo(target)
                        composer.choosingDestination = false
                    } label: {
                        HStack {
                            Image(systemName: "terminal")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: target.name).lineLimit(2)
                                Text(target.idle ? "待機中・会話未確認" : "手動貼り付け · \(target.state)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 2)
                            if composer.destination == target { Image(systemName: "checkmark").foregroundStyle(Color.ccAccent) }
                        }.padding(10).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var attachments: some View {
        ForEach(Array(composer.draft.items.enumerated()), id: \.element.id) { i, item in
            HStack(spacing: 6) {
                HStack(spacing: 8) {
                    Text("\(i+1)").font(ShelfType.note).foregroundStyle(.secondary).monospacedDigit()
                    ShelfItemPreview(item: item, size: 28)
                    Text(verbatim: item.displayTitle).font(ShelfType.body).lineLimit(1).truncationMode(.middle)
                    Spacer()
                }.overlay { MaterialDragSource(item: item) }
                if composer.draft.ready == nil {
                    Button { composer.toggle(item) } label: {
                        Image(systemName: "xmark").font(ShelfType.metadata).shelfIcon("素材を外す")
                    }.buttonStyle(ClipIconButton(size: 24)).foregroundStyle(.secondary)
                }
            }.font(ShelfType.body)
        }
    }

    private func receipt(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DetailTitle(title: "依頼を保存しました", icon: "checkmark.circle", back: model.dismissDetail)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label(composer.destination?.name ?? "自分で貼り付ける", systemImage: "paperplane")
                            .font(ShelfType.action).lineLimit(2)
                        Spacer(minLength: 4)
                        RequestDragHandle(reference: text)
                    }
                    if !composer.instruction.isEmpty {
                        Text(verbatim: composer.instruction).textSelection(.enabled).lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                    }
                    attachments
                    DisclosureGroup("依頼文を確認") {
                        Text(verbatim: text).font(ShelfType.note).textSelection(.enabled).padding(.vertical, 6)
                    }.font(ShelfType.action)
                }
            }
            errorMessage
            if composer.draft.placed {
                Text("Rexに入力を依頼しました。内容を確認し、送信はRexで行ってください。").font(.caption)
            } else if rex, let route = composer.destination, route.idle {
                if confirmPlacement {
                    Text("会話は未確認です。\(route.name) の入力欄が空で、目的の相手かを確認してください。")
                        .font(.caption).foregroundStyle(.orange)
                    Button("このペインに入力のみ") { Task { await composer.place() } }
                        .buttonStyle(ClipSecondaryButton())
                } else {
                    Button("Rexの入力欄に置く…") { confirmPlacement = true }
                        .buttonStyle(ClipSecondaryButton())
                }
            }
            if !composer.draft.placed && !confirmPlacement {
                Text(composer.draft.copied ? "コピー済み・未送信です。AIへドラッグまたは ⌘V" : "未送信です。AIの入力欄に依頼をドラッグできます。")
                    .font(ShelfType.note).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("編集に戻る") {
                    composer.draft.ready = nil
                    composer.draft.copied = false
                    composer.error = nil
                    composer.draft.placed = false
                    confirmPlacement = false
                }.buttonStyle(ClipSecondaryButton()).help("保存済みの依頼は残ります。再度保存すると別の依頼になります。")
                Spacer()
                Button(composer.draft.copied ? "もう一度コピー" : "依頼文をコピー") { if let id = composer.draft.ready { model.copyRequest(id) } }
                    .buttonStyle(ClipPrimaryButton()).help("依頼文をコピー（⌘⇧C）")
            }
        }
    }
}

@MainActor
struct TemplateEditor: View {
    @ObservedObject var model: ShelfSession
    @State private var rules: [HandoffTemplate] = []
    @State private var index = 0
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DetailTitle(title: "「いつもの」を編集", icon: "square.stack", back: model.dismissDetail)
            HStack {
                if !rules.isEmpty {
                    Picker("選択", selection: $index) {
                        ForEach(rules.indices, id: \.self) { i in
                            Text(rules[i].name.isEmpty ? "新しい指示" : rules[i].name).tag(i)
                        }
                    }.labelsHidden()
                }
                Button("指示を追加", systemImage: "plus") { rules.append(HandoffTemplate()); index = rules.count - 1 }
                    .buttonStyle(ClipLinkButton())
                    .disabled(rules.contains { !$0.valid })
            }
            if rules.indices.contains(index) {
                TextField("指示の名前", text: $rules[index].name).textFieldStyle(.roundedBorder)
                TextEditor(text: $rules[index].text).accessibilityLabel("定型の指示").clipEditorStyle()
                Button("この指示を削除", role: .destructive) {
                    let old = index
                    index = max(0, old - 1)
                    rules.remove(at: old)
                }
            } else { Spacer() }
            if let error = message ?? model.composer.templateError { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("保存") {
                    do { try model.composer.updateTemplates(rules); model.dismissDetail() }
                    catch { message = error.localizedDescription }
                }.buttonStyle(ClipPrimaryButton()).disabled(rules.contains { !$0.valid } || model.composer.templateError != nil)
            }
        }.onAppear { rules = model.composer.templates.isEmpty ? [HandoffTemplate()] : model.composer.templates }
    }
}
