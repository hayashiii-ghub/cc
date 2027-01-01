import CCCore
import Foundation
import Testing
@testable import CC

struct FinderLibraryTests {
    private func fixture(_ test: (FinderLibrary, CCBox) throws -> Void) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Library/Application Support"),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let box = CCBox(root: home.appendingPathComponent("cc/.local"))
        try box.prepare()
        try test(FinderLibrary(home: home), box)
    }

    private func resolve(_ alias: URL) throws -> URL {
        if try alias.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            return alias.resolvingSymlinksInPath()
        }
        return try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting]).resolvingSymlinksInPath()
    }

    private func project(_ home: URL, _ path: String, _ names: [String]) throws -> URL {
        let folder = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names { try Data(name.utf8).write(to: folder.appendingPathComponent(name)) }
        return folder
    }

    @Test func linksStayLocalAcrossStorageChangesAndRemovingALinkKeepsItsFiles() throws {
        try fixture { library, box in
            let downloads = try project(library.home, "Downloads", ["sample.txt"])
            let newBox = CCBox(root: library.home.appendingPathComponent("New"))
            var layout = FolderLayout(pinned: false, ai: true)
            layout.addLink(to: downloads)
            try library.apply(layout, storage: box, replacing: FolderLayout())
            let entry = library.entry
            #expect(try resolve(entry.appendingPathComponent("Downloads")).path == downloads.resolvingSymlinksInPath().path)
            #expect(try resolve(entry.appendingPathComponent("AI")).path == library.ai.resolvingSymlinksInPath().path)
            #expect(!FileManager.default.fileExists(atPath: entry.appendingPathComponent("Pinned").path))
            try library.switchLocation(from: box, to: newBox, categories: [], projects: [], layout: layout) {}
            #expect(try resolve(entry.appendingPathComponent("Inbox")).path == newBox.inbox.resolvingSymlinksInPath().path)
            #expect(try FileManager.default.contentsOfDirectory(atPath: newBox.root.path).sorted() == ["Inbox", "Pinned"])
            var changed = layout
            changed.links[0].name = "Recent"
            try library.apply(changed, storage: newBox, replacing: layout)
            #expect(try resolve(entry.appendingPathComponent("Recent")).path == downloads.resolvingSymlinksInPath().path)
            try library.apply(FolderLayout(), storage: newBox, replacing: changed)
            #expect(try FileManager.default.contentsOfDirectory(atPath: entry.path).sorted() == [".local", "Inbox", "Pinned"])
            #expect(try String(contentsOf: downloads.appendingPathComponent("sample.txt"), encoding: .utf8) == "sample.txt")
        }
    }

    @Test func existingFilesArePreservedAndFailedLinkEditsRollBack() throws {
        try fixture { library, box in
            let first = try project(library.home, "One/Inbox", [])
            let second = try project(library.home, "Two/Inbox", [])
            var original = FolderLayout()
            original.addLink(to: first)
            original.addLink(to: second)
            #expect(original.links.map(\.name) == ["Inbox 2", "Inbox 3"])
            try library.apply(original, storage: box, replacing: FolderLayout())
            let conflict = library.entry.appendingPathComponent("Mine")
            try Data("original".utf8).write(to: conflict)
            var next = original
            next.links[0].name = "Mine"
            next.pinned = false
            #expect(throws: CCBoxError.self) { try library.apply(next, storage: box, replacing: original) }
            #expect(try String(contentsOf: conflict, encoding: .utf8) == "original")
            #expect(try resolve(library.entry.appendingPathComponent("Inbox 2")).path == first.resolvingSymlinksInPath().path)
            #expect(FileManager.default.fileExists(atPath: library.entry.appendingPathComponent("Pinned").path))
            for name in ["", ".", "../escape", "AI", "PINNED", "inbox 3", "Foo\nBar"] {
                next.links[0].name = name
                #expect(throws: CCBoxError.self) { try next.validate() }
            }
            next = original
            next.addLink(to: first)
            #expect(throws: CCBoxError.self) { try next.validate() }
        }
    }

    @Test func finderPathsReachRealFilesAcrossStorageSwitches() throws {
        try fixture { library, local in
            let entry = library.home.appendingPathComponent("cc")
            #expect(library.entry.path == entry.path)
            let other = CCBox(root: library.home.appendingPathComponent("Cloud Drive/cc"))
            try library.prepareEntry(storage: local)
            _ = try local.addText("original", title: "File")
            let path = entry.appendingPathComponent("Inbox/File.txt")
            #expect(try String(contentsOf: path, encoding: .utf8) == "original")
            try library.switchLocation(from: local, to: other, categories: [], projects: []) {}
            #expect(!FileManager.default.fileExists(atPath: path.path))
            try Data("new".utf8).write(to: path)
            #expect(try other.list().first?.path == other.inbox.appendingPathComponent("File.txt").path)
            try library.switchLocation(from: other, to: local, categories: [], projects: []) {}
            #expect(try String(contentsOf: path, encoding: .utf8) == "original")
            #expect(try String(contentsOfFile: other.get("File.txt").path, encoding: .utf8) == "new")
        }
    }

    @Test func aRealInboxOrUnrelatedSymlinkIsNeverReplaced() throws {
        try fixture { library, local in
            let inbox = try project(library.entry, "Inbox", ["keep.txt"])
            #expect(throws: CCBoxError.self) { try library.prepareEntry(storage: local) }
            #expect(try String(contentsOf: inbox.appendingPathComponent("keep.txt"), encoding: .utf8) == "keep.txt")
        }
        try fixture { library, local in
            let link = library.entry.appendingPathComponent("Pinned")
            let other = library.home.appendingPathComponent("missing")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
            #expect(throws: CCBoxError.self) { try library.prepareEntry(storage: local) }
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == other.path)
            #expect(!FileManager.default.fileExists(atPath: library.entry.appendingPathComponent("Inbox").path))
        }
    }

    @Test func onlyAIConflictsCanBeReportedWithoutFailingFinderAccess() throws {
        try fixture { library, box in
            let link = library.entry.appendingPathComponent("AI")
            try Data("personal".utf8).write(to: link)
            for visible in [false, true] {
                let layout = FolderLayout(ai: visible)
                var warning: CCBoxError?
                try library.apply(layout, storage: box, onAIConflict: { warning = $0 })
                #expect(warning?.code == "alias_conflict")
                #expect(library.pointsToFolder("Inbox", target: box.inbox))
                #expect(throws: CCBoxError.self) { try library.apply(layout, storage: box) }
                #expect(throws: CCBoxError.self) {
                    try library.apply(layout, storage: box, replacing: FolderLayout(ai: !visible))
                }
                #expect(try Data(contentsOf: link) == Data("personal".utf8))
            }
            let inbox = library.entry.appendingPathComponent("Inbox")
            try FileManager.default.removeItem(at: inbox)
            try Data("preserve".utf8).write(to: inbox)
            #expect(throws: CCBoxError.self) {
                try library.apply(FolderLayout(), storage: box, onAIConflict: { _ in Issue.record("Wrong conflict") })
            }
            #expect(try Data(contentsOf: inbox) == Data("preserve".utf8))
        }
    }

    @Test func sameNameIsRejectedBeforePublishingEvenDisjointInstructions() throws {
        try fixture { library, box in
            let first = try project(library.home, "first/Demo", ["CLAUDE.md"])
            let second = try project(library.home, "second/Demo", ["AGENTS.md"])
            let work = try project(library.home, "work", ["AGENTS.md"])
            try library.show([.instructions], in: box, projects: [first])
            let rules = try resolve(library.ai.appendingPathComponent("Instructions"))
            #expect(!FileManager.default.fileExists(atPath: rules.appendingPathComponent("work").path))
            #expect(FileManager.default.fileExists(atPath: work.appendingPathComponent("AGENTS.md").path))
            #expect(throws: CCBoxError.self) { try library.show([.instructions], in: box, projects: [first, second]) }
            let demo = rules.appendingPathComponent("Projects/Demo")
            #expect(!FileManager.default.fileExists(atPath: demo.appendingPathComponent("AGENTS.md").path))
            #expect(try resolve(demo.appendingPathComponent("CLAUDE.md")).path == first.appendingPathComponent("CLAUDE.md").resolvingSymlinksInPath().path)
        }
    }

    @Test func lateFailureRestoresOnlyTheAliasesCreatedByThisOperation() throws {
        try fixture { library, box in
            let source = try project(library.home, "Demo", ["AGENTS.md", "CLAUDE.md"])
            let destination = try project(library.home, "Library/Application Support/cc-finder/Sources/Instructions/Projects/Demo", ["CLAUDE.md"])
            #expect(throws: CCBoxError.self) { try library.show([.instructions], in: box, projects: [source]) }
            #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("AGENTS.md").path))
            #expect(try Data(contentsOf: destination.appendingPathComponent("CLAUDE.md")) == Data("CLAUDE.md".utf8))
            #expect(!FileManager.default.fileExists(atPath: library.entry.appendingPathComponent("AI").path))
        }
    }

    @Test func projectRemovalWorksWhileHiddenAndPreservesOtherProjectsAndOriginals() throws {
        try fixture { library, box in
            let a = try project(library.home, "A", ["AGENTS.md", "CLAUDE.md"])
            let b = try project(library.home, "B", ["AGENTS.md"])
            try library.show([.instructions], in: box, projects: [a, b])
            let folder = try resolve(library.ai.appendingPathComponent("Instructions")).appendingPathComponent("Projects")
            try library.show([], in: box, projects: [a, b])
            try library.show([], in: box, projects: [b], previousProjects: [a, b])
            try library.show([.instructions], in: box, projects: [b])
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("A").path))
            #expect(try resolve(folder.appendingPathComponent("B/AGENTS.md")).path == b.appendingPathComponent("AGENTS.md").resolvingSymlinksInPath().path)
            #expect(try Data(contentsOf: a.appendingPathComponent("AGENTS.md")) == Data("AGENTS.md".utf8))
        }
    }

    @Test func removalStillWorksWhenAnInstructionFileWasDeleted() throws {
        try fixture { library, box in
            let source = try project(library.home, "Demo", ["AGENTS.md", "CLAUDE.md"])
            try library.show([.instructions], in: box, projects: [source])
            let folder = try resolve(library.ai.appendingPathComponent("Instructions")).appendingPathComponent("Projects/Demo")
            try FileManager.default.removeItem(at: source.appendingPathComponent("CLAUDE.md"))
            try library.show([.instructions], in: box, projects: [], previousProjects: [source])
            #expect(!FileManager.default.fileExists(atPath: folder.path))
            #expect(try Data(contentsOf: source.appendingPathComponent("AGENTS.md")) == Data("AGENTS.md".utf8))
        }
    }

    @Test func leftoverAliasesFromAnotherProjectCannotBeMixedOrRemoved() throws {
        try fixture { library, box in
            let first = try project(library.home, "first/Demo", ["CLAUDE.md"])
            let second = try project(library.home, "second/Demo", ["AGENTS.md"])
            try library.show([.instructions], in: box, projects: [first])
            let folder = try resolve(library.ai.appendingPathComponent("Instructions")).appendingPathComponent("Projects/Demo")
            #expect(throws: CCBoxError.self) { try library.show([.instructions], in: box, projects: [second]) }
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("AGENTS.md").path))
            try FileManager.default.removeItem(at: first.appendingPathComponent("CLAUDE.md"))
            #expect(throws: CCBoxError.self) {
                try library.show([.instructions], in: box, projects: [], previousProjects: [second])
            }
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("CLAUDE.md").path))
        }
    }

    @Test func switchingStorageRetargetsOnlyManagedAliasesAndRollsBackOnFailure() throws {
        try fixture { library, old in
            let next = CCBox(root: library.home.appendingPathComponent("new"))
            let link = library.entry.appendingPathComponent("Inbox")
            let ai = library.entry.appendingPathComponent("AI")
            try library.show([.instructions], in: old, projects: [])
            _ = try old.addText("Keep", title: "Original")
            let id = try library.entry.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            #expect(throws: POSIXError.self) {
                try library.switchLocation(from: old, to: next, categories: [.instructions], projects: []) {
                    throw POSIXError(.EACCES)
                }
            }
            #expect(try resolve(link).path == old.inbox.resolvingSymlinksInPath().path)
            try library.switchLocation(from: old, to: next, categories: [.instructions], projects: []) {}
            let newID = try library.entry.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            #expect(id?.isEqual(newID) == true)
            for folder in ["Inbox", "Pinned"] {
                let destination = try resolve(library.entry.appendingPathComponent(folder))
                #expect(destination.path == next.root.appendingPathComponent(folder).resolvingSymlinksInPath().path)
            }
            #expect(try resolve(ai).path == library.ai.resolvingSymlinksInPath().path)
            #expect(try old.list().count == 1)
            #expect(try next.list().isEmpty)
        }
    }

    @Test func storageSwitchLeavesOlderStorageContentsAlone() throws {
        try fixture { library, old in
            let files = FileManager.default
            let next = CCBox(root: library.home.appendingPathComponent("next"))
            try library.show([.instructions], in: old, projects: [])
            let shortcut = library.entry.appendingPathComponent("AI")
            let links = ["AI", ".cc-AI"].map { old.root.appendingPathComponent($0) }
            for link in links { try files.copyItem(at: shortcut, to: link) }
            #expect(throws: POSIXError.self) {
                try library.switchLocation(from: old, to: next, categories: [.instructions], projects: []) {
                    throw POSIXError(.EACCES)
                }
            }
            for link in links { #expect(try resolve(link).path == library.ai.resolvingSymlinksInPath().path) }
            try library.switchLocation(from: old, to: next, categories: [.instructions], projects: []) {}
            try library.show([.skills], in: next, projects: [])
            for link in links { #expect(try resolve(link).path == library.ai.resolvingSymlinksInPath().path) }
            #expect(try files.fileExists(atPath: resolve(shortcut).appendingPathComponent("Skills").path))
        }
    }

    @Test func preparingExistingStoragePreservesOldFilesAndLinks() throws {
        try fixture { library, box in
            let files = FileManager.default
            let link = box.root.appendingPathComponent("AI")
            let unrelated = box.root.appendingPathComponent(".cc-AI")
            try library.show([.instructions], in: box, projects: [])
            try files.copyItem(at: library.entry.appendingPathComponent("AI"), to: link)
            try files.copyItem(at: library.entry.appendingPathComponent("Pinned"), to: unrelated)
            try library.prepareEntry(storage: box, showAI: true)
            #expect(try resolve(link).path == library.ai.resolvingSymlinksInPath().path)
            try files.removeItem(at: link)
            try Data("personal".utf8).write(to: link)
            try library.show([], in: box, projects: [])
            #expect(try String(contentsOf: link, encoding: .utf8) == "personal")
            #expect(try resolve(unrelated).path == box.root.appendingPathComponent("Pinned").resolvingSymlinksInPath().path)
        }
    }

    @Test func switchingStorageDoesNotReplaceUserFiles() throws {
        try fixture { library, old in
            try library.prepareEntry(storage: old)
            let next = CCBox(root: library.home.appendingPathComponent("new"))
            let pinned = library.entry.appendingPathComponent("Pinned")
            try FileManager.default.removeItem(at: pinned)
            try Data("personal".utf8).write(to: pinned)
            #expect(throws: CCBoxError.self) {
                try library.switchLocation(from: old, to: next, categories: [], projects: []) { Issue.record("Saved on failure") }
            }
            #expect(try resolve(library.entry.appendingPathComponent("Inbox")).path == old.inbox.resolvingSymlinksInPath().path)
            #expect(try Data(contentsOf: pinned) == Data("personal".utf8))
        }
    }

    @Test func entryIsLocalAndLinksOnlyTheTwoStorageFolders() throws {
        try fixture { library, storage in
            try library.prepareEntry(storage: storage)
            try library.prepareEntry(storage: storage)
            for name in ["Inbox", "Pinned"] {
                let link = library.entry.appendingPathComponent(name)
                #expect(try resolve(link).path == storage.root.appendingPathComponent(name).resolvingSymlinksInPath().path)
                let target = storage.root.appendingPathComponent(name)
                #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
                #expect(library.folderAlias(to: target, in: library.entry) == nil)
                #expect(library.folderAlias(to: target, in: storage.root) == nil)
            }
            #expect(!FileManager.default.fileExists(atPath: storage.root.appendingPathComponent("AI").path))
            #expect(try storage.list().isEmpty)
        }
    }

    @Test func folderIconsIgnoreFilesAndAliasesToAnotherTarget() throws {
        try fixture { library, box in
            try library.prepareEntry(storage: box)
            let name = box.inbox.lastPathComponent
            let other = library.home.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
            #expect(library.folderAlias(to: other, in: library.entry) == nil)
            let file = library.entry.appendingPathComponent(name)
            try FileManager.default.removeItem(at: file)
            try Data("personal".utf8).write(to: file)
            #expect(library.folderAlias(to: box.inbox, in: library.entry) == nil)
        }
    }

    @Test func aliasesFollowChosenSourcesAndAreExcludedFromTransfers() throws {
        try fixture { library, box in
            let files = FileManager.default
            let project = library.home.appendingPathComponent("work/projects/Demo")
            try files.createDirectory(at: project, withIntermediateDirectories: true)
            let source = project.appendingPathComponent("AGENTS.md")
            try Data("private".utf8).write(to: source)
            let chosen: Set<AICategory> = [.instructions, .memories]
            try library.show(chosen, in: box, projects: [project])
            let ai = try resolve(library.entry.appendingPathComponent("AI"))
            #expect(library.folderAlias(to: library.ai, in: library.entry)?.lastPathComponent == "AI")
            let link = ai.appendingPathComponent("Instructions")
            let instruction = try resolve(link).appendingPathComponent("Projects/Demo/AGENTS.md")
            #expect(try resolve(instruction).path == source.resolvingSymlinksInPath().path)
            #expect(!files.fileExists(atPath: ai.appendingPathComponent("Skills").path))
            #expect(try box.list().isEmpty)
            #expect(throws: CCBoxError.self) { try box.get("AI") }
            #expect(throws: CCBoxError.self) { try box.add(instruction) }
            #expect(throws: CCBoxError.self) { try box.add(ai) }
            try library.show([.memories], in: box, projects: [])
            #expect(!files.fileExists(atPath: link.path))
            try library.show([], in: box, projects: [])
            #expect(!files.fileExists(atPath: library.entry.appendingPathComponent("AI").path))
            try library.show(chosen, in: box, projects: [project])
            #expect(try resolve(instruction).path == source.resolvingSymlinksInPath().path)
            #expect(try String(contentsOf: source, encoding: .utf8) == "private")
        }
    }

    @Test func existingFilesAndRedirectedDirectoriesArePreserved() throws {
        try fixture { library, box in
            let ai = library.entry.appendingPathComponent("AI")
            try FileManager.default.createDirectory(at: library.entry, withIntermediateDirectories: true)
            try Data("personal".utf8).write(to: ai)
            #expect(throws: CCBoxError.self) { try library.show([.skills], in: box, projects: []) }
            #expect(try String(contentsOf: ai, encoding: .utf8) == "personal")
            let cloud = library.entry
            try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
            let link = cloud.appendingPathComponent("Inbox")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: box.inbox)
            #expect(throws: CCBoxError.self) { try library.prepareEntry(storage: box) }
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == box.inbox.path)
        }
    }
}
