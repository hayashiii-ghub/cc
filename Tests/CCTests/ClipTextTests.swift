import AppKit
import Carbon.HIToolbox
import Testing
@testable import CC

@MainActor
struct ClipTextTests {
    @Test func recognizesTextAndCodeWithoutInstalledEditors() {
        for name in ["draft.md", "notes.TXT", "main.swift", "app.ts", "view.tsx", "data.json", "script.py", "index.html"] {
            #expect(ClipText.supports(URL(fileURLWithPath: "/tmp/" + name)))
        }
        for name in ["archive.zip", "scan.pdf", "image.png", "notes.rtfd", "run.bin"] {
            #expect(!ClipText.supports(URL(fileURLWithPath: "/tmp/" + name)))
        }
        #expect(!ClipText.supports(URL(string: "https://example.com/file.txt")!))
        #expect(!ClipText.supports(URL(fileURLWithPath: "/tmp/docs.md", isDirectory: true)))
    }

    @Test func avoidsTruncationAndRejectsBinaryContent() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        defer { try? FileManager.default.removeItem(at: url) }
        for data in [Data([65, 0, 66]), Data([0xff, 0xff]), Data(repeating: 65, count: 2 * 1024 * 1024 + 1)] {
            try data.write(to: url)
            #expect(throws: ClipText.ReadError.self) { try ClipText.load(url) }
        }
        try Data([0xef, 0xbb, 0xbf, 65]).write(to: url)
        #expect(try ClipText.load(url) == "A")
    }
}
