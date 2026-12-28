import Foundation
import Testing
@testable import CCCore

struct CCBoxTests {
    @Test func homeFolderIsTheLocalPresetAndSavedFoldersStayInPlace() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let local = home.appendingPathComponent("cc/.local", isDirectory: true)
        #expect(CCBox.finderURL().path == home.appendingPathComponent("cc").path)
        #expect(CCBox.defaultURL.path == local.path)
        #expect(CCBox(root: local).location == .local)
        #expect(CCBox(root: CCBox.iCloudURL).location == .iCloud)
        for name in ["Documents/cc", "Documents/Projects/cc", "Library/Application Support/cc-finder/Local/cc"] {
            let original = home.appendingPathComponent(name, isDirectory: true)
            let box = CCBox(root: original)
            #expect(box.location == .custom)
            #expect(box.root.path == original.path)
        }
    }

    private func withFixture(_ body: (URL, CCBox) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir, CCBox(root: dir.appendingPathComponent("cc", isDirectory: true)))
    }

    @Test func rejectsStorageOverlappingTheEntryAndRedirectedLocalParents() throws {
        try withFixture { home, _ in
            let entry = CCBox.finderURL(in: home)
            let local = CCBox(root: entry.appendingPathComponent(".local"))
            for url in [entry, entry.appendingPathComponent("Inbox"), entry.appendingPathComponent(".local/Inbox")] {
                #expect(throws: CCBoxError.self) { try CCBox(root: url).validateLocation(in: home, createIfMissing: true) }
            }
            let outside = home.appendingPathComponent("other")
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: entry, withDestinationURL: outside)
            #expect(throws: CCBoxError.self) { try local.validateLocation(in: home, createIfMissing: true) }
            #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
        }
    }

    @Test func cloudDriveCheckDoesNotAssumeThatSyncIsOff() throws {
        try withFixture { drive, box in
            try CCBox.checkCloudDrive(at: drive, hasIdentity: true)
            #expect(throws: CCBoxError.cloudUnavailable) {
                try CCBox.checkCloudDrive(at: drive, hasIdentity: false)
            }
            #expect(throws: CCBoxError.cloudMissing) {
                try CCBox.checkCloudDrive(at: box.root, hasIdentity: false)
            }
            #expect(!FileManager.default.fileExists(atPath: box.root.path))
            try Data().write(to: box.root)
            #expect(throws: CCBoxError.cloudMissing) {
                try CCBox.checkCloudDrive(at: box.root, hasIdentity: true)
            }
            #expect(CCBoxError.cloudUnavailable.code == "cloud_unavailable")
            #expect(CCBoxError.cloudUnavailable.message != CCBoxError.cloudMissing.message)
            #expect(!CCBoxError.cloudUnavailable.message.contains("Turn on"))
        }
    }

    @Test func explicitPermissionErrorsAreDistinctFromAnUnavailableAccount() {
        #expect(CCBoxError.isAccessDenied(POSIXError(.EACCES)))
        #expect(CCBoxError.isAccessDenied(POSIXError(.EPERM)))
        #expect(CCBoxError.isAccessDenied(CocoaError(.fileWriteNoPermission)))
        #expect(CCBoxError.isAccessDenied(CocoaError(.fileReadNoPermission)))
        #expect(CCBoxError.isAccessDenied(CCBoxError.cloudAccessDenied))
        #expect(!CCBoxError.isAccessDenied(POSIXError(.ENOENT)))
        #expect(!CCBoxError.isAccessDenied(CCBoxError.cloudUnavailable))
    }

    @Test func copiesAreIndependentAndFinderOwnsNames() throws {
        try withFixture { root, box in
            let original = root.appendingPathComponent("手書き 1.txt")
            try Data("original".utf8).write(to: original)
            let added = try box.add(original)
            try Data("updated".utf8).write(to: original)
            #expect(try String(contentsOfFile: added.path, encoding: .utf8) == "original")
            #expect(throws: CCBoxError.self) { try box.add(original) }
            let moved = box.inbox.appendingPathComponent("renamed.txt")
            try FileManager.default.moveItem(atPath: added.path, toPath: moved.path)
            #expect(try box.get("renamed.txt").id == "renamed.txt")
            #expect(throws: CCBoxError.self) { try box.get(added.id) }
            _ = try box.addText("message", title: "Note")
            #expect(try FileManager.default.contentsOfDirectory(atPath: box.inbox.path).sorted() == [
                "Note.txt", "renamed.txt"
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
            let note = try box.addText("Hello\n", title: "Reply", to: .pinned)
            #expect(note.id == "Pinned/Reply.txt")
            #expect(try box.list().isEmpty)
            #expect(try box.list(in: .pinned).map(\.id).sorted() == ["Pinned/Logo.png", note.id])
            #expect(try box.get("Pinned/Logo.png").path == pin.path)
            #expect(throws: CCBoxError.self) { try box.get(transfer.id) }
            #expect(throws: CCBoxError.self) { try box.add(original, to: .pinned) }
            #expect(try Data(contentsOf: pin) == Data(contentsOf: original))
            _ = try box.addText("Different", title: "Reply")
            try box.prepare()
            #expect(try box.list().map(\.id) == ["Reply.txt"])
            #expect(try box.list(in: .pinned).map(\.id).sorted() == ["Pinned/Logo.png", note.id])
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
            for id in ["Pinned", "PINNED"] {
                #expect(throws: CCBoxError.self) { try box.trash(id) }
                #expect(throws: CCBoxError.self) { try box.add(replacement, replacing: id) }
            }
            #expect(try box.list(in: .pinned).map(\.id) == ["Pinned/keep.txt"])
            #expect(try String(contentsOf: saved, encoding: .utf8) == "keep")
        }
    }

    @Test func observingOnlyPreparesExistingDirectories() throws {
        try withFixture { root, box in
            let files = FileManager.default
            #expect(throws: Error.self) { try box.prepare(createIfMissing: false) }
            #expect(!files.fileExists(atPath: box.root.path))
            try files.createDirectory(at: box.root, withIntermediateDirectories: false)
            try box.prepare(createIfMissing: false)
            #expect(try files.contentsOfDirectory(atPath: box.root.path).sorted() == ["Inbox", "Pinned"])
            let target = root.appendingPathComponent("Elsewhere")
            try files.moveItem(at: box.root, to: target)
            try files.createSymbolicLink(at: box.root, withDestinationURL: target)
            #expect(throws: CCBoxError.self) { try box.prepare(createIfMissing: false) }
        }
    }

    @Test func countMatchesTransfersAndIgnoresFinderMetadataWithoutRestoringMissingFolders() throws {
        try withFixture { root, box in
            let files = FileManager.default
            #expect(throws: Error.self) { try box.transferCount() }
            #expect(!files.fileExists(atPath: box.root.path))
            try box.prepare()
            for name in ["Icon\r", ".DS_Store", ".cc-pending"] {
                try Data("metadata".utf8).write(to: box.inbox.appendingPathComponent(name))
            }
            _ = try box.addText("keep", title: "Logo", to: .pinned)
            #expect(try box.transferCount() == 0)
            #expect(try box.list().isEmpty)
            #expect(throws: CCBoxError.self) { try box.get("Icon\r") }
            #expect(throws: CCBoxError.self) { try box.trash("icon\r") }
            _ = try box.addText("shared", title: "Note")
            let transfer = box.inbox.appendingPathComponent("Files")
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
            try files.createSymbolicLink(at: box.root.appendingPathComponent("Other"), withDestinationURL: outside)
            _ = try box.addText("transfer", title: "Test")
            #expect(try box.list().map(\.id) == ["Test.txt"])
            for folder in CCBox.Folder.allCases {
                #expect(throws: CCBoxError.self) { try box.list(in: folder) }
                #expect(throws: CCBoxError.self) { try box.addText("text", title: "Reply", to: folder) }
            }
            #expect(throws: CCBoxError.self) { try box.get("Other/secret.txt") }
            #expect(throws: CCBoxError.self) { try box.trash("Other/secret.txt") }
            #expect(try files.contentsOfDirectory(atPath: outside.path) == ["secret.txt"])
            #expect(try String(contentsOf: conflict, encoding: .utf8) == "original")
            try files.removeItem(at: conflict)
            try files.createSymbolicLink(at: conflict, withDestinationURL: outside)
            #expect(throws: CCBoxError.self) { try box.list(in: .pinned) }
            #expect(throws: CCBoxError.self) { try box.get("Pinned/secret.txt") }
            #expect(throws: CCBoxError.self) { try box.trash("Pinned/secret.txt") }
            #expect(try Data(contentsOf: outside.appendingPathComponent("secret.txt")) == Data("private".utf8))
        }
    }

    @Test func differentlyCasedFoldersFollowTheVolumeRules() throws {
        try withFixture { _, box in
            let lowercase = box.root.appendingPathComponent("pinned")
            try FileManager.default.createDirectory(at: lowercase, withIntermediateDirectories: true)
            let caseSensitive = !FileManager.default.fileExists(atPath: box.root.appendingPathComponent("Pinned").path)
            try Data("saved".utf8).write(to: lowercase.appendingPathComponent("note.txt"))
            #expect(try box.list().isEmpty)
            #expect(try box.list(in: .pinned).map(\.id) == (caseSensitive ? [] : ["Pinned/note.txt"]))
        }
    }

    @Test func rejectsPathsAndSymlinks() throws {
        try withFixture { root, box in
            try box.prepare()
            let outsider = root.appendingPathComponent("secret")
            try Data("private".utf8).write(to: outsider)
            for name in ["..", "", ".", ".hidden", "../secret", "a/b", "/tmp", "a\0b",
                         "Pinned/", "Pinned/..", "Pinned/.hidden", "Pinned/../secret", "Pinned/a/b", "Pinned//a"] {
                #expect(throws: CCBoxError.self) { try box.get(name) }
                #expect(throws: CCBoxError.self) { try box.trash(name) }
                #expect(throws: CCBoxError.self) { try box.addText("note", title: name) }
            }
            let link = box.inbox.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outsider)
            #expect(try box.list().isEmpty)
            #expect(throws: CCBoxError.self) { try box.get("link") }
            #expect(throws: CCBoxError.self) { try box.add(outsider, replacing: "link") }
            #expect(try String(contentsOf: outsider, encoding: .utf8) == "private")
            let alias = root.appendingPathComponent("linked")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: box.root)
            #expect(throws: CCBoxError.self) { try CCBox(root: alias).prepare() }
        }
    }

    @Test func rejectsNestedLinksAndRecursiveCopies() throws {
        try withFixture { root, box in
            try box.prepare()
            #expect(throws: CCBoxError.self) { try box.add(root) }
            let directory = root.appendingPathComponent("project")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            let link = directory.appendingPathComponent("external")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: box.root)
            #expect(throws: CCBoxError.self) { try box.add(directory) }
            try FileManager.default.removeItem(at: link)
            _ = try box.add(directory)
            #expect(throws: CCBoxError.self) { try box.add(box.inbox.appendingPathComponent("project")) }
            #expect(try box.list().map(\.kind) == ["folder"])
        }
    }

    @Test func missingReplacementAndConflictingNamesLeaveNoStagingFiles() throws {
        try withFixture { root, box in
            let file = root.appendingPathComponent("source")
            try Data("new".utf8).write(to: file)
            #expect(throws: CCBoxError.self) { try box.add(file, replacing: "gone") }
            _ = try box.addText("first", title: "same.txt")
            #expect(throws: CCBoxError.self) { try box.addText("next", title: "same") }
            #expect(try FileManager.default.contentsOfDirectory(atPath: box.inbox.path).sorted() == [
                "same.txt"
            ])
            #expect(try String(contentsOfFile: box.get("same.txt").path, encoding: .utf8) == "first")
        }
    }

    @Test func filesOutsideInboxAreNotTransferItems() throws {
        try withFixture { _, box in
            try box.prepare()
            let original = box.root.appendingPathComponent("Note.txt")
            try Data("original".utf8).write(to: original)
            #expect(try box.list().isEmpty)
            #expect(try box.transferCount() == 0)
            for id in ["Note.txt", "Legacy/Note.txt", "../Note.txt"] {
                #expect(throws: CCBoxError.self) { try box.get(id) }
                #expect(throws: CCBoxError.self) { try box.trash(id) }
            }
            let added = try box.addText("copy", title: "Note")
            #expect(try String(contentsOfFile: added.path, encoding: .utf8) == "copy")
            #expect(try String(contentsOf: original, encoding: .utf8) == "original")
        }
    }

    @Test func inboxCannotRedirectTheCLI() throws {
        try withFixture { root, box in
            try FileManager.default.createDirectory(at: box.root, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: box.inbox, withDestinationURL: root)
            #expect(throws: CCBoxError.self) { try box.addText("hi", title: "secret") }
            #expect(throws: CCBoxError.self) { try box.list() }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("secret.txt").path))
        }
    }
}
