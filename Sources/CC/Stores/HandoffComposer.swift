import CCCore
import Combine
import Foundation

struct HandoffTemplate: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var text = ""
    var valid: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct HandoffDraft {
    var items: [ShelfItem]
    var text = ""
    var templates: [UUID] = []
    var ready: UUID?
    var placed = false
    var copied = false
    var canPrepare: Bool {
        !items.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !templates.isEmpty
    }
}

@MainActor
final class HandoffComposer: ObservableObject {
    private let repository: CCRepository
    private var templateURL: URL { repository.rootURL.appendingPathComponent("templates.json") }
    private struct Key: Hashable {
        let original: [UUID]
        let destination: String
    }
    private var saved: [Key: HandoffDraft] = [:]
    private var base: [ShelfItem] = []
    private var key: Key { Key(original: base.map(\.id), destination: destination?.id ?? "manual") }

    @Published private(set) var destination: RexDestination?
    @Published private(set) var templates: [HandoffTemplate] = []
    @Published private(set) var routes: [RexDestination] = []
    @Published private(set) var loading = false
    @Published private(set) var saving = false
    @Published var draft = HandoffDraft(items: [])
    @Published var picking = false
    @Published var choosingDestination = false
    @Published var editingTemplates = false
    @Published var error: String?
    private(set) var templateError: String?
    var hasUnsavedDrafts: Bool { !saved.isEmpty || (draft.ready == nil && draft.canPrepare) }

    init(repository: CCRepository) {
        self.repository = repository
        if FileManager.default.fileExists(atPath: templateURL.path) {
            do { templates = try JSONDecoder().decode([HandoffTemplate].self, from: Data(contentsOf: templateURL)) }
            catch { templateError = error.localizedDescription }
        }
    }

    func updateTemplates(_ values: [HandoffTemplate]) throws {
        guard templateError == nil, values.allSatisfy(\.valid) else { throw CocoaError(.fileWriteUnknown) }
        try JSONEncoder().encode(values).write(to: templateURL, options: .atomic)
        templates = values
        let valid = Set(values.map(\.id))
        draft.templates.removeAll { !valid.contains($0) }
        for key in Array(saved.keys) { saved[key]?.templates.removeAll { !valid.contains($0) } }
    }

    private func remember() {
        if draft.canPrepare && draft.ready == nil && (draft.items != base || !draft.text.isEmpty || !draft.templates.isEmpty) { saved[key] = draft }
        else { saved[key] = nil }
    }

    func begin(_ items: [ShelfItem]) {
        guard !saving else { return }
        remember()
        base = items
        choosingDestination = false
        destination = nil
        draft = saved[key] ?? HandoffDraft(items: items)
        picking = false
        error = nil
    }

    func switchTo(_ target: RexDestination?) {
        guard !saving, destination != target else { return }
        remember()
        destination = target
        draft = saved[key] ?? HandoffDraft(items: base)
        error = nil
    }

    func clearDrafts() {
        saved = [:]
        base = []
        draft = HandoffDraft(items: [])
        destination = nil
        picking = false
        choosingDestination = false
        editingTemplates = false
        error = nil
    }

    func discard() {
        saved[key] = nil
        draft = HandoffDraft(items: [])
        error = nil
    }

    func toggle(_ item: ShelfItem) {
        guard !saving, draft.ready == nil else { return }
        if draft.items.contains(where: { $0.id == item.id }) {
            draft.items.removeAll { $0.id == item.id }
        } else {
            draft.items.append(item)
        }
    }

    var selectedTemplates: [HandoffTemplate] {
        draft.templates.compactMap { id in templates.first { $0.id == id } }
    }

    var instruction: String {
        ([draft.text] + selectedTemplates.map { "【\($0.name)】\n\($0.text)" })
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    var reference: String? {
        guard let id = draft.ready else { return nil }
        return Self.reference(for: id)
    }

    static func reference(for id: UUID) -> String {
        let cli = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/cc-box")
        let command = FileManager.default.isExecutableFile(atPath: cli.path)
            ? "'" + cli.path.replacingOccurrences(of: "'", with: "'\\''") + "'" : "cc-box"
        return "cc: の依頼を進めてください。\(command) request \(id.uuidString) で指示と素材を読み、成果物は同じCLIで reply \(id.uuidString) に --source を付けて返してください。"
    }

    @discardableResult
    func prepare() async -> UUID? {
        guard !saving, draft.canPrepare, draft.ready == nil else { return draft.ready }
        let target = destination?.name ?? "手動"
        let text = instruction
        var inputs: [CCInput] = []
        for item in draft.items {
            switch item.clipboardPayload {
            case .file(let url): inputs.append(.file(url))
            case .link(let url): inputs.append(.link(url))
            case .text(let value): inputs.append(.text(value))
            case .picture(let data, let ext): inputs.append(.image(data, ext))
            case nil: error = "素材を読み込めません。選び直してください。"; return nil
            }
        }
        let first = text.firstMeaningfulLine(limit: 60)
        let name = first.isEmpty ? draft.items.first?.displayTitle ?? "依頼" : first
        saving = true
        defer { saving = false }
        do {
            let id = try await Task.detached(priority: .userInitiated) { [repository, inputs] in
                try repository.createRequest(title: name, target: target, instruction: text, inputs: inputs)
            }.value
            saved[key] = nil
            draft.ready = id
            error = nil
            return id
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func discover() async {
        guard !loading else { return }
        loading = true
        routes = await Task.detached(priority: .utility) { RexDestination.discover() }.value
        loading = false
    }

    func place() async {
        guard !saving, let destination, let reference, !draft.placed else { return }
        saving = true
        defer { saving = false }
        do {
            try await Task.detached { try destination.place(reference: reference) }.value
            draft.placed = true
        } catch { self.error = "宛先を確認できません。手動で貼り付けてください。" }
    }
}
