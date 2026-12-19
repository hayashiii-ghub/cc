import Darwin
import Foundation

// Darwin exposes the flock struct under the same name as the C lock function.
@_silgen_name("flock")
private func ccFlock(_ descriptor: Int32, _ operation: Int32) -> Int32

public struct CCRepository: Sendable {
    public let rootURL: URL

    public static var defaultRootURL: URL {
        if let directory = ProcessInfo.processInfo.environment["CC_DATA_DIR"], !directory.isEmpty {
            return URL(fileURLWithPath: directory, isDirectory: true).standardizedFileURL
        }
        return applicationRootURL
    }

    public static var applicationRootURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("cc", isDirectory: true)
    }

    public init(rootURL: URL = CCRepository.defaultRootURL) {
        self.rootURL = rootURL.standardizedFileURL
    }

    public func list() throws -> [CCRecord] {
        try transaction { try readDatabase().records }
    }

    public func shelfSnapshot(waitForLock: Bool) throws -> (records: [CCRecord], contentURLs: [UUID: URL]) {
        let records = try transaction(waitForLock: waitForLock) { try readDatabase().records }
        var urls: [UUID: URL] = [:]
        for record in records where record.relativePath != nil {
            urls[record.id] = try? managedContentURL(record, validatesTree: false)
        }
        return (records, urls)
    }

    public func get(_ id: UUID) throws -> CCRecord {
        let record = try transaction { try registeredRecord(id, in: readDatabase()) }
        _ = try managedContentURL(record)
        return record
    }

    public func contentURL(for record: CCRecord) throws -> URL? {
        let registered = try transaction {
            let registered = try registeredRecord(record.id, in: readDatabase())
            guard registered == record else {
                throw failure("invalid_record", "The item does not match its registered snapshot.")
            }
            return registered
        }
        return try managedContentURL(registered)
    }

    public func contentURLs(for records: [CCRecord]) throws -> [UUID: URL] {
        let registered = try transaction {
            Dictionary(uniqueKeysWithValues: try readDatabase().records.map { ($0.id, $0) })
        }
        var result: [UUID: URL] = [:]
        for record in records where record.relativePath != nil && registered[record.id] == record {
            if let url = try? managedContentURL(record, validatesTree: false) {
                result[record.id] = url
            }
        }
        return result
    }

    public func request(_ id: UUID) throws -> [CCRecord] {
        let records = try list()
        guard let header = records.first(where: { $0.id == id && $0.handoff?.role == .request }) else {
            throw failure("not_found", "The request is unavailable. Check its UUID.")
        }
        return [header] + records.filter { $0.handoff?.id == id && $0.handoff?.role == .input }
    }

    public func createRequest(title: String, target: String, instruction: String, inputs: [CCInput]) throws -> UUID {
        let id = UUID()
        let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !inputs.isEmpty else { throw failure("empty_request", "Add a message or material.") }
        let header = CCRecord(
            id: id, kind: .text, title: title.isEmpty ? "依頼" : title,
            text: text.isEmpty ? "添付した素材を確認してください。" : instruction, source: "human",
            note: CCHandoff(.request, id: id, label: target).note, createdAt: Date())
        try validateRecord(header)
        let staging = CCRepository(rootURL: rootURL.appendingPathComponent(".request-\(id.uuidString)"))
        try transaction { try ensurePrivateDirectory(staging.rootURL) }
        defer { try? FileManager.default.removeItem(at: staging.rootURL) }
        var records = [header]
        for (index, input) in inputs.enumerated() {
            let note = CCHandoff(.input, id: id, label: "\(index + 1)").note
            let item: CCRecord
            switch input {
            case .file(let url):
                item = try staging.addFile(url, note: note)
            case .link(let url): item = try staging.addLink(url, note: note)
            case .text(let value): item = try staging.addText(value, note: note)
            case .image(let data, let ext):
                guard Self.imageExtensions.contains(ext.lowercased()) else {
                    throw failure("invalid_input", "Unsupported image format.")
                }
                let url = staging.rootURL.appendingPathComponent("Image-\(index + 1).\(ext)")
                try data.write(to: url, options: .withoutOverwriting)
                item = try staging.addFile(url, note: note)
            }
            records.append(CCRecord(id: item.id, kind: item.kind, title: item.title, text: item.text,
                                    source: item.source, note: item.note, createdAt: item.createdAt,
                                    relativePath: item.relativePath))
        }

        // Publish the entire ordered selection in one index write. An unreadable
        // attachment must never leave part of a private draft on the shared list.
        try transaction {
            var database = try readDatabase()
            var moved: [URL] = []
            do {
                for record in records where record.relativePath != nil {
                    let destination = assetDirectory(record.id)
                    try FileManager.default.moveItem(at: staging.assetDirectory(record.id), to: destination)
                    moved.append(destination)
                }
                database.records.append(contentsOf: records)
                try writeDatabase(database)
            } catch {
                for url in moved { try? FileManager.default.removeItem(at: url) }
                throw error
            }
        }
        return id
    }

    private func checkReply(_ note: String?, in database: Database) throws {
        guard let tag = CCHandoff(note: note), tag.role == .reply else { return }
        guard database.records.contains(where: { $0.id == tag.id && $0.handoff?.role == .request }) else {
            throw failure("not_found", "Cannot reply to a missing request.")
        }
    }

    public func addFile(_ url: URL, source: String = "human", note: String? = nil) throws -> CCRecord {
        try validateSource(source)
        guard url.isFileURL else { throw failure("invalid_input", "Add a local file or folder.") }
        let sourceURL = url.standardizedFileURL
        if (rootURL.resolvingSymlinksInPath().path + "/").hasPrefix(sourceURL.resolvingSymlinksInPath().path + "/") {
            throw failure("invalid_input", "Cannot include the cc: data folder.")
        }
        try validateTransferTree(sourceURL)
        let name = sourceURL.lastPathComponent
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != "/", name != ".", name != ".." else {
            throw failure("invalid_input", "The file or folder needs a name.")
        }

        let id = UUID()
        let directory = assetDirectory(id)
        let candidates = try transaction {
            let records = try readDatabase().records
            try ensurePrivateDirectory(directory)
            return records.filter { $0.source == source && $0.title == name && $0.note == note && $0.relativePath != nil }
        }
        let destination = directory.appendingPathComponent(name)
        var committed = false
        defer {
            if !committed { try? FileManager.default.removeItem(at: directory) }
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        try validateTransferTree(destination)
        try protectTree(destination)
        let duplicateIDs = Set(candidates.compactMap { record -> UUID? in
            guard let existing = try? managedContentURL(record),
                  FileManager.default.contentsEqual(atPath: existing.path, andPath: destination.path) else { return nil }
            return record.id
        })
        let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
        let kind: CCItemKind = attributes[.type] as? FileAttributeType == .typeDirectory
            ? .folder : (Self.imageExtensions.contains(destination.pathExtension.lowercased()) ? .image : .file)

        return try transaction {
            var database = try readDatabase()
            try checkReply(note, in: database)
            if let existing = database.records.first(where: { duplicateIDs.contains($0.id) }) {
                return existing
            }
            let record = CCRecord(
                id: id,
                kind: kind,
                title: name,
                source: source,
                note: note,
                createdAt: Date(),
                originalPath: sourceURL.path,
                relativePath: "assets/\(id.uuidString)/\(name)"
            )
            try append(record, to: &database)
            committed = true
            return record
        }
    }

    public func addText(
        _ text: String,
        title: String? = nil,
        source: String = "human",
        note: String? = nil
    ) throws -> CCRecord {
        try validateSource(source)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw failure("invalid_input", "Text must not be empty.")
        }
        let resolvedTitle: String
        if let title {
            let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw failure("invalid_input", "The title must not be empty.") }
            resolvedTitle = value
        } else {
            let line = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? "Text"
            resolvedTitle = String(line.prefix(80))
        }

        return try transaction {
            var database = try readDatabase()
            try checkReply(note, in: database)
            if let existing = database.records.first(where: {
                $0.kind == .text && $0.text == text && $0.source == source && $0.note == note
                    && (title == nil || $0.title == resolvedTitle)
            }) {
                return existing
            }
            let record = CCRecord(
                id: UUID(), kind: .text, title: resolvedTitle, text: text,
                source: source, note: note, createdAt: Date()
            )
            try append(record, to: &database)
            return record
        }
    }

    public func addLink(_ url: URL, source: String = "human", note: String? = nil) throws -> CCRecord {
        try validateSource(source)
        guard url.scheme != nil, !url.isFileURL else {
            throw failure("invalid_input", "Use an absolute link, or add a local file.")
        }
        return try transaction {
            var database = try readDatabase()
            try checkReply(note, in: database)
            if let existing = database.records.first(where: {
                $0.kind == .link && $0.text == url.absoluteString && $0.source == source && $0.note == note
            }) {
                return existing
            }
            let record = CCRecord(
                id: UUID(), kind: .link, title: url.host(percentEncoded: false) ?? url.absoluteString,
                text: url.absoluteString, source: source, note: note, createdAt: Date()
            )
            try append(record, to: &database)
            return record
        }
    }

    public func remove(_ id: UUID) throws {
        try remove(ids: [id])
    }

    package struct Removal {
        fileprivate let token: UUID
        fileprivate let order: [UUID]
        fileprivate let records: [CCRecord]

        package var ids: Set<UUID> { Set(records.map(\.id)) }
    }

    private struct PendingCleanup: Codable {
        let token: UUID
        let files: Set<UUID>
    }

    private var cleanupURL: URL { rootURL.appendingPathComponent(".pending-removal.json") }

    // The CLI must stop seeing removed items immediately. Only the app retains the
    // metadata for Undo. On a restart the ID-only journal lets us reclaim leftover copies.
    package func removeForUndo(_ ids: Set<UUID>) throws -> Removal {
        try transaction {
            var database = try readDatabase()
            let records = database.records.filter { ids.contains($0.id) }
            guard !ids.isEmpty, records.count == ids.count else {
                throw failure("not_found", "The shelf changed. Select the items again.")
            }
            // A reply may have landed after the UI took its snapshot. Don't orphan it.
            let requests = Set(records.filter { $0.handoff?.role == .request }.map(\.id))
            if !requests.isEmpty, database.records.contains(where: { record in
                guard !ids.contains(record.id), let tag = record.handoff else { return false }
                return requests.contains(tag.id)
            }) {
                throw failure("conflict", "依頼に新しい項目が届きました。一覧を確認してください。")
            }
            try finishCleanup(keeping: database.records)
            let receipt = Removal(token: UUID(), order: database.records.map(\.id), records: records)
            let files = Set(records.filter { $0.relativePath != nil }.map(\.id))
            let cleanup = PendingCleanup(token: receipt.token, files: files)
            try JSONEncoder().encode(cleanup).write(to: cleanupURL, options: .atomic)
            database.records.removeAll { ids.contains($0.id) }
            try writeDatabase(database)
            return receipt
        }
    }

    package func undoRemoval(_ receipt: Removal) throws {
        try transaction {
            guard try pendingCleanup()?.token == receipt.token else {
                throw failure("expired", "This removal can no longer be undone.")
            }
            let current = try readDatabase().records
            var byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
            for record in receipt.records {
                guard byID[record.id] == nil else { throw failure("conflict", "That item is already on the shelf.") }
                byID[record.id] = record
            }
            // Never resurrect items separately removed by an agent or lose later arrivals.
            let previous = receipt.order.compactMap { byID.removeValue(forKey: $0) }
            try writeDatabase(Database(records: previous + current.filter { byID[$0.id] != nil }))
            try? FileManager.default.removeItem(at: cleanupURL)
        }
    }

    package func finishRemoval() throws {
        guard FileManager.default.fileExists(atPath: cleanupURL.path) else { return }
        try transaction { try finishCleanup(keeping: readDatabase().records) }
    }

    private func pendingCleanup() throws -> PendingCleanup? {
        guard let attributes = try attributesIfPresent(cleanupURL) else { return nil }
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw failure("invalid_store", "The pending removal file is not a regular file.")
        }
        return try JSONDecoder().decode(PendingCleanup.self, from: Data(contentsOf: cleanupURL))
    }

    private func finishCleanup(keeping records: [CCRecord]) throws {
        guard let cleanup = try pendingCleanup() else { return }
        // A crash between writing the journal and the index leaves registered files intact.
        try removeAssets(cleanup.files.subtracting(records.map(\.id)))
        try FileManager.default.removeItem(at: cleanupURL)
    }

    public func remove(ids: Set<UUID>) throws {
        guard !ids.isEmpty else { return }
        try transaction {
            var database = try readDatabase()
            let records = database.records.filter { ids.contains($0.id) }
            guard records.count == ids.count else {
                throw failure("not_found", "No registered cc: item has that ID.")
            }
            try deleting(records: records) {
                database.records.removeAll { ids.contains($0.id) }
                try writeDatabase(database)
            }
        }
    }

    @discardableResult
    public func clear(expectedIDs: Set<UUID>? = nil) throws -> Bool {
        try transaction {
            let database = try readDatabase()
            if let expectedIDs, Set(database.records.map(\.id)) != expectedIDs {
                return false
            }
            try deleting(records: database.records) { try writeDatabase(Database(records: [])) }
            return true
        }
    }

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "tif", "tiff", "heic", "heif", "webp", "svg", "bmp", "avif", "ico"
    ]

    private struct Database: Codable {
        var schemaVersion = 1
        var records: [CCRecord]
    }

    private var recordsURL: URL { rootURL.appendingPathComponent("records.json") }
    private var assetsURL: URL { rootURL.appendingPathComponent("assets", isDirectory: true) }

    private func assetDirectory(_ id: UUID) -> URL {
        assetsURL.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func failure(_ code: String, _ message: String) -> CCRepositoryError {
        CCRepositoryError(code: code, message: message)
    }

    private func validateSource(_ source: String) throws {
        guard CCSource.isValid(source) else {
            throw failure(
                "invalid_source",
                "Source must be a name of 1–64 characters (up to 256 UTF-8 bytes), without control characters or surrounding whitespace."
            )
        }
    }

    private func transaction<T>(waitForLock: Bool = true, _ body: () throws -> T) throws -> T {
        do {
            guard rootURL.isFileURL else { throw failure("invalid_input", "The data directory must be local.") }
            try ensurePrivateDirectory(rootURL)
            try ensurePrivateDirectory(assetsURL)
            let lockURL = rootURL.appendingPathComponent(".lock")
            let descriptor = Darwin.open(lockURL.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { Darwin.close(descriptor) }
            guard Darwin.fchmod(descriptor, 0o600) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            let operation = waitForLock ? LOCK_EX : LOCK_EX | LOCK_NB
            while ccFlock(descriptor, operation) != 0 {
                if !waitForLock && errno == EWOULDBLOCK {
                    throw failure("store_busy", "The shelf is being updated.")
                }
                guard errno == EINTR else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            }
            defer { _ = ccFlock(descriptor, LOCK_UN) }
            return try body()
        } catch let error as CCRepositoryError {
            throw error
        } catch {
            throw failure("io_error", error.localizedDescription)
        }
    }

    private func ensurePrivateDirectory(_ url: URL) throws {
        if let attributes = try attributesIfPresent(url) {
            guard attributes[.type] as? FileAttributeType == .typeDirectory else {
                throw failure("unsafe_path", "A cc: storage directory is not a regular directory.")
            }
        } else {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private func attributesIfPresent(_ url: URL) throws -> [FileAttributeKey: Any]? {
        do {
            return try FileManager.default.attributesOfItem(atPath: url.path)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private func readDatabase() throws -> Database {
        guard let attributes = try attributesIfPresent(recordsURL) else { return Database(records: []) }
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw failure("corrupt_store", "cc: records are not a regular file. The store was kept unchanged.")
        }
        let data = try Data(contentsOf: recordsURL)
        let database: Database
        do {
            database = try JSONDecoder().decode(Database.self, from: data)
        } catch {
            throw failure("corrupt_store", "cc: records are invalid. The store was kept unchanged.")
        }
        guard database.schemaVersion == 1 else {
            throw failure("unsupported_schema", "This cc: data version is unsupported. The store was kept unchanged.")
        }
        guard Set(database.records.map(\.id)).count == database.records.count else {
            throw failure("corrupt_store", "cc: records contain duplicate IDs. The store was kept unchanged.")
        }
        for record in database.records {
            do { try validateRecord(record) } catch {
                throw failure("corrupt_store", "cc: item metadata is invalid. The store was kept unchanged.")
            }
        }
        return database
    }

    private func registeredRecord(_ id: UUID, in database: Database) throws -> CCRecord {
        guard let record = database.records.first(where: { $0.id == id }) else {
            throw failure("not_found", "No registered cc: item has that ID.")
        }
        return record
    }

    private func validateRecord(_ record: CCRecord) throws {
        try validateSource(record.source)
        guard !record.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              record.createdAt.timeIntervalSinceReferenceDate.isFinite else {
            throw failure("invalid_record", "Invalid cc: item metadata.")
        }
        switch record.kind {
        case .file, .folder, .image:
            guard let relativePath = record.relativePath else { throw failure("invalid_record", "Missing managed path.") }
            let components = relativePath.components(separatedBy: "/")
            guard components.count == 3, components[0] == "assets",
                  components[1] == record.id.uuidString, components[2] == record.title,
                  !components[2].isEmpty, components[2] != ".", components[2] != "..",
                  record.text == nil else { throw failure("unsafe_path", "Invalid managed snapshot path.") }
        case .text:
            guard record.relativePath == nil, record.originalPath == nil,
                  let text = record.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw failure("invalid_record", "Invalid stored text.")
            }
        case .link:
            guard record.relativePath == nil, record.originalPath == nil,
                  let text = record.text, let url = URL(string: text), url.scheme != nil, !url.isFileURL else {
                throw failure("invalid_record", "Invalid stored link.")
            }
        }
    }

    private func managedContentURL(_ record: CCRecord, validatesTree: Bool = true) throws -> URL? {
        try validateRecord(record)
        guard record.relativePath != nil else { return nil }
        let directory = assetDirectory(record.id)
        guard let attributes = try attributesIfPresent(directory),
              attributes[.type] as? FileAttributeType == .typeDirectory else {
            throw failure("missing_content", "The registered snapshot is missing or unsafe.")
        }
        let url = directory.appendingPathComponent(record.title)
        guard let attributes = try attributesIfPresent(url) else {
            throw failure("missing_content", "The registered snapshot is missing.")
        }
        let expected: FileAttributeType = record.kind == .folder ? .typeDirectory : .typeRegular
        guard attributes[.type] as? FileAttributeType == expected else {
            throw failure("unsafe_path", "The registered snapshot is not the expected file or folder.")
        }
        if validatesTree { try validateTransferTree(url) }
        return url
    }

    private func protectTree(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let type = attributes[.type] as? FileAttributeType
        try setPrivatePermissions(url, attributes: attributes)
        if type == .typeDirectory,
           let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) {
            for case let child as URL in enumerator {
                let attributes = try FileManager.default.attributesOfItem(atPath: child.path)
                try setPrivatePermissions(child, attributes: attributes)
            }
        }
    }

    private func setPrivatePermissions(_ url: URL, attributes: [FileAttributeKey: Any]) throws {
        let permissions: Int
        if attributes[.type] as? FileAttributeType == .typeDirectory {
            permissions = 0o700
        } else {
            let original = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            permissions = 0o600 | (original & 0o100)
        }
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
    }

    private func append(_ record: CCRecord, to database: inout Database) throws {
        try validateRecord(record)
        database.records.append(record)
        try writeDatabase(database)
    }

    private func writeDatabase(_ database: Database) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(database)
        let temporary = rootURL.appendingPathComponent(".records-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw failure("io_error", "The cc: records file could not be written.")
        }
        let handle = try FileHandle(forWritingTo: temporary)
        do { try handle.synchronize(); try handle.close() } catch { try? handle.close(); throw error }
        guard Darwin.rename(temporary.path, recordsURL.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func deleting(records: [CCRecord], commit: () throws -> Void) throws {
        try commit()
        try removeAssets(Set(records.filter { $0.relativePath != nil }.map(\.id)))
    }

    private func removeAssets(_ ids: Set<UUID>) throws {
        var failedCleanup = false
        for id in ids {
            let directory = assetDirectory(id)
            do {
                guard try attributesIfPresent(directory) != nil else { continue }
                try FileManager.default.removeItem(at: directory)
            } catch {
                failedCleanup = true
            }
        }
        if failedCleanup {
            throw failure("cleanup_failed", "Removed from the shelf; saved-copy cleanup failed. Original files were not changed.")
        }
    }
}

func validateTransferTree(_ url: URL) throws {
    let attributes: [FileAttributeKey: Any]
    do {
        attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
        throw CCRepositoryError(code: "not_found", message: "The file or folder does not exist.")
    }
    let type = attributes[.type] as? FileAttributeType
    guard type == .typeRegular || type == .typeDirectory else {
        throw CCRepositoryError(code: "unsafe_path", message: "cc: accepts regular files and folders without symbolic links.")
    }
    if type == .typeDirectory {
        var enumerationError: Error?
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: nil,
            errorHandler: { _, error in enumerationError = error; return false }
        ) else { throw CCRepositoryError(code: "io_error", message: "The folder could not be read.") }
        for case let child as URL in enumerator {
            let type = try FileManager.default.attributesOfItem(atPath: child.path)[.type] as? FileAttributeType
            guard type == .typeRegular || type == .typeDirectory else {
                throw CCRepositoryError(code: "unsafe_path", message: "Folders must not contain symbolic links or special files.")
            }
        }
        if let enumerationError { throw enumerationError }
    }
}
