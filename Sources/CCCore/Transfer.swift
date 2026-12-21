import Foundation

public struct CCBoxError: Error, LocalizedError, Codable, Equatable, Sendable {
    public let code: String
    public let message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }

    public var errorDescription: String? { message }
}

func validateTransferTree(_ url: URL) throws {
    let attributes: [FileAttributeKey: Any]
    do {
        attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
        throw CCBoxError(code: "not_found", message: "The file or folder does not exist.")
    }
    let type = attributes[.type] as? FileAttributeType
    guard type == .typeRegular || type == .typeDirectory else {
        throw CCBoxError(code: "unsafe_path", message: "cc: accepts regular files and folders without symbolic links.")
    }
    if type == .typeDirectory {
        var enumerationError: Error?
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: nil,
            errorHandler: { _, error in enumerationError = error; return false }
        ) else { throw CCBoxError(code: "io_error", message: "The folder could not be read.") }
        for case let child as URL in enumerator {
            let type = try FileManager.default.attributesOfItem(atPath: child.path)[.type] as? FileAttributeType
            guard type == .typeRegular || type == .typeDirectory else {
                throw CCBoxError(code: "unsafe_path", message: "Folders must not contain symbolic links or special files.")
            }
        }
        if let enumerationError { throw enumerationError }
    }
}
