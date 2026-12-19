import Foundation
import UniformTypeIdentifiers

enum ClipText {
    // Some source formats have no declared text type on a Mac without a code editor.
    private static let extensions: Set<String> = [
        "txt", "text", "md", "markdown", "mdown", "mdx", "rst", "adoc", "log", "csv", "tsv",
        "c", "h", "cpp", "cc", "cxx", "hpp", "hh", "hxx", "m", "mm", "swift",
        "js", "mjs", "cjs", "jsx", "ts", "mts", "cts", "tsx", "json", "jsonc", "json5",
        "yaml", "yml", "toml", "ini", "conf", "config", "env", "properties",
        "py", "pyi", "ipynb", "rb", "php", "go", "rs", "java", "kt", "kts", "scala",
        "sh", "bash", "zsh", "fish", "ps1", "bat", "cmd", "html", "htm", "xhtml",
        "css", "scss", "sass", "less", "xml", "xsl", "sql", "vue", "svelte", "astro",
        "graphql", "gql", "tex"
    ]

    static func supports(_ url: URL) -> Bool {
        guard url.isFileURL, !url.hasDirectoryPath else { return false }
        let ext = url.pathExtension.lowercased()
        if extensions.contains(ext) { return true }
        guard let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .plainText) || type.conforms(to: .sourceCode)
    }

    enum ReadError: Error { case unsupported, tooLarge }

    static func load(_ url: URL) throws -> String {
        guard supports(url),
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw ReadError.unsupported }

        // Read one extra byte to reject oversized files without copying a truncated prefix.
        let limit = 2 * 1024 * 1024
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ReadError.tooLarge }
        let utf16 = data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff])
        guard let text = String(data: data, encoding: utf16 ? .utf16 : .utf8), !text.utf8.contains(0)
        else { throw ReadError.unsupported }
        return text.first == "\u{feff}" ? String(text.dropFirst()) : text
    }
}
