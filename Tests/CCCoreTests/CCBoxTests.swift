import Foundation
import Testing
@testable import CCCore

struct CCBoxTests {
    private func withFixture(_ body: (URL, CCBox) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir, CCBox(root: dir.appendingPathComponent("cc", isDirectory: true)))
    }

    @Test func shelfCopyUsesTheStoredFileAndNeverReplacesAnotherCopy() throws {
        try withFixture { root, box in
            let shelf = CCRepository(rootURL: root.appendingPathComponent("shelf"))
            let original = root.appendingPathComponent("Report.txt")
            try Data("saved".utf8).write(to: original)
            let record = try shelf.addFile(original)
            let other = try shelf.addText("Not selected")
            try Data("edited".utf8).write(to: original)
            let copy = try box.copyFromShelf(record.id, in: shelf, to: .pinned)
            #expect(copy.id == "Pinned/Report.txt")
            #expect(try Data(contentsOf: URL(fileURLWithPath: copy.path)) == Data("saved".utf8))
            try Data("Finder edit".utf8).write(to: URL(fileURLWithPath: copy.path))
            #expect(throws: CCRepositoryError.self) { try box.copyFromShelf(record.id, in: shelf, to: .pinned) }
            #expect(try String(contentsOfFile: copy.path, encoding: .utf8) == "Finder edit")
            let saved = try #require(try shelf.contentURL(for: record))
            #expect(try Data(contentsOf: saved) == Data("saved".utf8))
            #expect(try Data(contentsOf: original) == Data("edited".utf8))
            #expect(try shelf.get(other.id) == other)
            #expect(try box.list().isEmpty)
            #expect(try box.list(in: .pinned).map(\.id) == [copy.id])
        }
    }

    @Test func shelfTextAndLinksStayPlainTextAndCannotRedirectTheDestination() throws {
        try withFixture { root, box in
            let shelf = CCRepository(rootURL: root.appendingPathComponent("shelf"))
            let note = try shelf.addText("  依頼の本文\n", title: "../Outside")
            let link = try shelf.addLink(#require(URL(string: "https://example.com/example")))
            let result = try box.copyFromShelf(note.id, in: shelf, to: .snippets)
            #expect(result.id == "Snippets/Note-\(note.id.uuidString).txt")
            #expect(try String(contentsOfFile: result.path, encoding: .utf8) == note.text)
            #expect(!FileManager.default.fileExists(atPath: box.root.appendingPathComponent("Outside.txt").path))
            let web = try box.copyFromShelf(link.id, in: shelf)
            #expect(web.id == "example.com.txt")
            #expect(try String(contentsOfFile: web.path, encoding: .utf8) == link.text)
            #expect(try shelf.get(note.id) == note)
            #expect(try shelf.get(link.id) == link)
        }
    }

    @Test func shelfCopyRejectsOverlappingStoresAndMissingItemsBeforeWriting() throws {
        try withFixture { root, box in
            let shelf = CCRepository(rootURL: root.appendingPathComponent("shelf"))
            let note = try shelf.addText("keep")
            for invalid in [shelf.rootURL, root, shelf.rootURL.appendingPathComponent("inside")] {
                #expect(throws: CCRepositoryError.self) { try CCBox(root: invalid).copyFromShelf(note.id, in: shelf) }
                #expect(!FileManager.default.fileExists(atPath: invalid.appendingPathComponent("Pinned").path))
            }
            #expect(throws: CCRepositoryError.self) { try box.copyFromShelf(UUID(), in: shelf) }
            #expect(!FileManager.default.fileExists(atPath: box.root.path))
        }
    }

    @Test func copiesAreIndependentAndFinderOwnsNames() throws {
        try withFixture { root, box in
            let original = root.appendingPathComponent("手書き 1.txt")
            try Data("original".utf8).write(to: original)
            let added = try box.add(original)
            try Data("updated".utf8).write(to: original)
            #expect(try String(contentsOfFile: added.path, encoding: .utf8) == "original")
            #expect(throws: CCRepositoryError.self) { try box.add(original) }
            let moved = box.root.appendingPathComponent("renamed.txt")
            try FileManager.default.moveItem(atPath: added.path, toPath: moved.path)
            #expect(try box.get("renamed.txt").id == "renamed.txt")
            #expect(throws: CCRepositoryError.self) { try box.get(added.id) }
            _ = try box.addText("message", title: "Note")
            #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path).sorted() == [
                "Note.txt", "Pinned", "Snippets", "renamed.txt"
            ])
            try FileManager.default.removeItem(at: moved)
            #expect(try box.list().map(\.id) == ["Note.txt"])
            #expect(try String(contentsOf: original, encoding: .utf8) == "updated")
        }
    }

    @Test func finderCanOrganizeTransfersWithoutChangingTheirContents() throws {
        try withFixture { root, box in
            let files = FileManager.default
            let original = root.appendingPathComponent("Logo.png")
            try Data([1, 2, 3]).write(to: original)
            let transfer = try box.add(original)
            let pin = box.root.appendingPathComponent("Pinned/Logo.png")
            try files.moveItem(atPath: transfer.path, toPath: pin.path)
            let note = try box.addText("Hello\n", title: "Reply", to: .snippets)
            #expect(note.id == "Snippets/Reply.txt")
            #expect(try box.list().isEmpty)
            #expect(try box.list(in: .pinned).map(\.id) == ["Pinned/Logo.png"])
            #expect(try box.get("Pinned/Logo.png").path == pin.path)
            #expect(throws: CCRepositoryError.self) { try box.get(transfer.id) }
            #expect(throws: CCRepositoryError.self) { try box.add(original, to: .pinned) }
            #expect(try Data(contentsOf: pin) == Data(contentsOf: original))
            _ = try box.addText("Different", title: "Reply")
            try box.prepare()
            #expect(try box.list().map(\.id) == ["Reply.txt"])
            #expect(try box.list(in: .snippets).map(\.id) == [note.id])
            #expect(try String(contentsOfFile: box.get(note.id).path, encoding: .utf8) == "Hello\n")
        }
    }

    @Test func existingFoldersAreReusedAndCannotBeRemovedAsTransfers() throws {
        try withFixture { root, box in
            let files = FileManager.default
            let pinned = box.root.appendingPathComponent("Pinned")
            try files.createDirectory(at: pinned, withIntermediateDirectories: true)
            let saved = pinned.appendingPathComponent("keep.txt")
            try Data("keep".utf8).write(to: saved)
            let replacement = root.appendingPathComponent("new")
            try files.createDirectory(at: replacement, withIntermediateDirectories: false)
            try box.prepare()
            for id in ["Pinned", "PINNED", "snippets", "Snippets"] {
                #expect(throws: CCRepositoryError.self) { try box.trash(id) }
                #expect(throws: CCRepositoryError.self) { try box.add(replacement, replacing: id) }
            }
            #expect(try box.list(in: .pinned).map(\.id) == ["Pinned/keep.txt"])
            #expect(try String(contentsOf: saved, encoding: .utf8) == "keep")
            #expect(try box.list(in: .snippets).isEmpty)
        }
    }

    @Test func countMatchesTransfersAndIgnoresFinderMetadataWithoutRestoringMissingFolders() throws {
        try withFixture { root, box in
            let files = FileManager.default
            #expect(throws: Error.self) { try box.transferCount() }
            #expect(!files.fileExists(atPath: box.root.path))
            try box.prepare()
            for name in ["Icon\r", ".DS_Store", ".cc-pending"] {
                try Data("metadata".utf8).write(to: box.root.appendingPathComponent(name))
            }
            _ = try box.addText("keep", title: "Logo", to: .pinned)
            _ = try box.addText("prompt", title: "Note", to: .snippets)
            #expect(try box.transferCount() == 0)
            #expect(try box.list().isEmpty)
            #expect(throws: CCRepositoryError.self) { try box.get("Icon\r") }
            #expect(throws: CCRepositoryError.self) { try box.trash("icon\r") }
            _ = try box.addText("shared", title: "Note")
            let transfer = box.root.appendingPathComponent("Files")
            try files.createDirectory(at: transfer, withIntermediateDirectories: false)
            try Data().write(to: transfer.appendingPathComponent("File.txt"))
            #expect(try box.transferCount() == 2)
            #expect(try box.transferCount() == box.list().count)
            try files.moveItem(at: box.root, to: root.appendingPathComponent("Moved"))
            #expect(throws: Error.self) { try box.transferCount() }
            #expect(!files.fileExists(atPath: box.root.path))
        }
    }

    @Test func fileAndSymlinkConflictsDoNotBlockOrdinaryTransfersOrRedirectAccess() throws {
        try withFixture { root, box in
            let files = FileManager.default
            try files.createDirectory(at: box.root, withIntermediateDirectories: false)
            let conflict = box.root.appendingPathComponent("Pinned")
            try Data("original".utf8).write(to: conflict)
            let outside = root.appendingPathComponent("outside")
            try files.createDirectory(at: outside, withIntermediateDirectories: false)
            try Data("private".utf8).write(to: outside.appendingPathComponent("secret.txt"))
            try files.createSymbolicLink(at: box.root.appendingPathComponent("Snippets"), withDestinationURL: outside)
            _ = try box.addText("transfer", title: "Test")
            #expect(try box.list().map(\.id) == ["Pinned", "Test.txt"])
            for folder in CCBox.Folder.allCases {
                #expect(throws: CCRepositoryError.self) { try box.list(in: folder) }
                #expect(throws: CCRepositoryError.self) { try box.addText("text", title: "Reply", to: folder) }
            }
            #expect(throws: CCRepositoryError.self) { try box.get("Snippets/secret.txt") }
            #expect(throws: CCRepositoryError.self) { try box.trash("Snippets/secret.txt") }
            #expect(try files.contentsOfDirectory(atPath: outside.path) == ["secret.txt"])
            #expect(try String(contentsOf: conflict, encoding: .utf8) == "original")
        }
    }

    @Test func differentlyCasedFoldersFollowTheVolumeRules() throws {
        try withFixture { _, box in
            let lowercase = box.root.appendingPathComponent("pinned")
            try FileManager.default.createDirectory(at: lowercase, withIntermediateDirectories: true)
            let caseSensitive = !FileManager.default.fileExists(atPath: box.root.appendingPathComponent("Pinned").path)
            try Data("saved".utf8).write(to: lowercase.appendingPathComponent("note.txt"))
            #expect(try box.list().map(\.id) == (caseSensitive ? ["pinned"] : []))
            #expect(try box.list(in: .pinned).map(\.id) == (caseSensitive ? [] : ["Pinned/note.txt"]))
        }
    }

    @Test func rejectsPathsAndSymlinks() throws {
        try withFixture { root, box in
            try box.prepare()
            let outsider = root.appendingPathComponent("secret")
            try Data("private".utf8).write(to: outsider)
            for name in ["..", "", ".", ".hidden", "../secret", "a/b", "/tmp", "a\0b",
                         "Pinned/", "Snippets/..", "Pinned/.hidden", "Pinned/../secret", "Snippets/a/b", "Pinned//a"] {
                #expect(throws: CCRepositoryError.self) { try box.get(name) }
                #expect(throws: CCRepositoryError.self) { try box.trash(name) }
                #expect(throws: CCRepositoryError.self) { try box.addText("note", title: name) }
            }
            let link = box.root.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outsider)
            #expect(try box.list().isEmpty)
            #expect(throws: CCRepositoryError.self) { try box.get("link") }
            #expect(throws: CCRepositoryError.self) { try box.add(outsider, replacing: "link") }
            #expect(try String(contentsOf: outsider, encoding: .utf8) == "private")
            let alias = root.appendingPathComponent("linked")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: box.root)
            #expect(throws: CCRepositoryError.self) { try CCBox(root: alias).prepare() }
        }
    }

    @Test func rejectsNestedLinksAndRecursiveCopies() throws {
        try withFixture { root, box in
            try box.prepare()
            #expect(throws: CCRepositoryError.self) { try box.add(root) }
            let directory = root.appendingPathComponent("project")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let link = directory.appendingPathComponent("external")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: box.root)
            #expect(throws: CCRepositoryError.self) { try box.add(directory) }
            try FileManager.default.removeItem(at: link)
            _ = try box.add(directory)
            #expect(throws: CCRepositoryError.self) { try box.add(box.root.appendingPathComponent("project")) }
            #expect(try box.list().map(\.kind) == ["folder"])
        }
    }

    @Test func missingReplacementAndConflictingNamesLeaveNoStagingFiles() throws {
        try withFixture { root, box in
            let file = root.appendingPathComponent("source")
            try Data("new".utf8).write(to: file)
            #expect(throws: CCRepositoryError.self) { try box.add(file, replacing: "gone") }
            _ = try box.addText("first", title: "same.txt")
            #expect(throws: CCRepositoryError.self) { try box.addText("next", title: "same") }
            #expect(try FileManager.default.contentsOfDirectory(atPath: box.root.path).sorted() == [
                "Pinned", "Snippets", "same.txt"
            ])
            #expect(try String(contentsOfFile: box.get("same.txt").path, encoding: .utf8) == "first")
        }
    }
}
