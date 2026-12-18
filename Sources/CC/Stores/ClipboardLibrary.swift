import AppKit
import CCCore
import Combine

@MainActor
final class ClipboardLibrary: ObservableObject {
    let pins: CCRepository
    let downloadsURL: URL
    @Published private(set) var pinned: [ShelfItem] = []
    @Published private(set) var downloads: [ShelfItem] = []
    @Published private(set) var downloadError: String?
    @Published private(set) var pinError: String?
    @Published private(set) var saving = false
    @Published private(set) var unpinned: CCRepository.Removal?
    private var unpinTask: Task<Void, Never>?
    private var originals: [UUID: String] = [:]
    private var linked: [UUID: UUID] = [:]
    private var watch: Task<Void, Never>?

    init(root: URL, downloads: URL? = nil) {
        pins = CCRepository(rootURL: root.appendingPathComponent("Pins", isDirectory: true))
        downloadsURL = downloads ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        if FileManager.default.fileExists(atPath: pins.rootURL.path) { refreshPins() }
    }

    func pin(for item: ShelfItem) -> ShelfItem? {
        pinned.first {
            if item.id == $0.id || linked[item.id] == $0.id { return true }
            if let path = item.url, path.isFileURL { return originals[$0.id] == path.path }
            return item.clipboardImage == nil && $0.kind == item.kind && $0.clipboardPayload == item.clipboardPayload
        }
    }

    private func refreshPins() {
        do {
            let (records, urls) = try pins.shelfSnapshot(waitForLock: true)
            originals = Dictionary(uniqueKeysWithValues: records.compactMap { record in
                record.originalPath.map { (record.id, $0) }
            })
            pinned = records.map { ShelfItem(record: $0, url: urls[$0.id]) }
            pinError = nil
        } catch { pinError = error.localizedDescription }
    }

    func unpin(_ ids: Set<UUID>) throws {
        if unpinned != nil { finishUnpin() }
        unpinned = try pins.removeForUndo(ids)
        refreshPins()
        unpinTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            if !Task.isCancelled { self?.finishUnpin() }
        }
    }

    func undoUnpin() throws {
        guard let unpinned else { return }
        try pins.undoRemoval(unpinned)
        unpinTask?.cancel()
        self.unpinned = nil
        refreshPins()
    }

    func finishUnpin() {
        unpinTask?.cancel()
        if let unpinned {
            let ids = unpinned.ids
            linked = linked.filter { !ids.contains($0.value) }
            self.unpinned = nil
        }
        do { try pins.finishRemoval() }
        catch { pinError = error.localizedDescription }
    }

    func save(_ items: [ShelfItem]) async throws {
        guard !saving else { return }
        if unpinned != nil { finishUnpin() }
        saving = true
        defer { saving = false; refreshPins() }
        for item in items where pin(for: item) == nil {
            guard let payload = item.clipboardPayload else { throw CocoaError(.fileReadNoSuchFile) }
            let record = try await Task.detached(priority: .userInitiated) { [pins] in
                switch payload {
                case .text(let text): return try pins.addText(text, title: item.title)
                case .link(let url): return try pins.addLink(url)
                case .file(let url): return try pins.addFile(url)
                case .picture(let bytes, let ext):
                    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                            attributes: [.posixPermissions: 0o700])
                    defer { try? FileManager.default.removeItem(at: dir) }
                    let path = dir.appendingPathComponent("Image").appendingPathExtension(ext)
                    try bytes.write(to: path, options: .withoutOverwriting)
                    return try pins.addFile(path)
                }
            }.value
            if item.clipboardImage != nil { linked[item.id] = record.id }
        }
    }

    func watchDownloads() {
        stopWatching()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshDownloads()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stopWatching() {
        watch?.cancel()
        watch = nil
    }

    func refreshDownloads() async {
        do {
            let previous = Dictionary(uniqueKeysWithValues: downloads.compactMap { item in
                item.url.map { ($0, item) }
            })
            let latest = try await Task.detached(priority: .utility) { [downloadsURL] in
                let keys: Set<URLResourceKey> = [.contentModificationDateKey, .addedToDirectoryDateKey,
                                                .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]
                let urls = try FileManager.default.contentsOfDirectory(at: downloadsURL,
                    includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
                let entries = urls.compactMap { url -> ShelfItem? in
                    guard !["crdownload", "download", "part"].contains(url.pathExtension.lowercased()),
                          let values = try? url.resourceValues(forKeys: keys),
                          values.isSymbolicLink != true, values.isRegularFile == true || values.isDirectory == true
                    else { return nil }
                    let date = values.addedToDirectoryDate ?? values.contentModificationDate ?? .distantPast
                    if let existing = previous[url], existing.createdAt == date { return existing }
                    var item = ShelfItem(clipboard: .file(url))
                    item.createdAt = date
                    item.originApp = "com.apple.finder"
                    return item
                }
                return Array(entries.sorted { $0.createdAt < $1.createdAt }.suffix(100))
            }.value
            guard !Task.isCancelled else { return }
            if downloads != latest { downloads = latest }
            if downloadError != nil { downloadError = nil }
        } catch {
            guard !Task.isCancelled else { return }
            downloads = []
            downloadError = error.localizedDescription
        }
    }
}
