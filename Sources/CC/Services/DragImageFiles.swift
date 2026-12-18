import Foundation
import UniformTypeIdentifiers

enum DragImageFiles {
    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("work.hayashigoto.cc.drag", isDirectory: true)
    private static let lifetime: TimeInterval = 3600

    static func write(_ image: ClipboardImage) throws -> URL {
        guard let type = UTType(image.typeIdentifier), type.conforms(to: .image),
              let ext = type.preferredFilenameExtension else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        try image.data.write(to: url, options: .withoutOverwriting)
        // Terminals may paste a path and only open it when the user submits a command.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + lifetime) {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    static func removeExpired() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder,
            includingPropertiesForKeys: [.creationDateKey, .isRegularFileKey]) else { return }
        for file in files where UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil {
            guard let attrs = try? file.resourceValues(forKeys: [.creationDateKey, .isRegularFileKey]),
                  attrs.isRegularFile == true, let date = attrs.creationDate,
                  date.timeIntervalSinceNow < -lifetime else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
