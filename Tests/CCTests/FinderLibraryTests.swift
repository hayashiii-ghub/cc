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
        let box = CCBox(root: home.appendingPathComponent("cc"))
        try box.prepare()
        try test(FinderLibrary(home: home), box)
    }

    private func resolve(_ alias: URL) throws -> URL {
        try URL(resolvingAliasFileAt: alias, options: [.withoutUI, .withoutMounting]).resolvingSymlinksInPath()
    }

    private func project(_ home: URL, _ path: String, _ names: [String]) throws -> URL {
        let folder = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in names { try Data(name.utf8).write(to: folder.appendingPathComponent(name)) }
        return folder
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
            #expect(!FileManager.default.fileExists(atPath: box.root.appendingPathComponent("AI").path))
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

    @Test func switchingStorageRetiresTheOldEntryOnlyAfterSuccessfulSelection() throws {
        try fixture { library, old in
            let next = CCBox(root: library.home.appendingPathComponent("new"))
            let before = old.root.appendingPathComponent("AI")
            let after = next.root.appendingPathComponent("AI")
            try library.show([.instructions], in: old, projects: [])
            #expect(throws: POSIXError.self) {
                try library.switchLocation(from: old, to: next, categories: [.instructions], projects: []) {
                    throw POSIXError(.EACCES)
                }
            }
            #expect(try resolve(before).path == library.ai.resolvingSymlinksInPath().path)
            #expect(!FileManager.default.fileExists(atPath: after.path))
            try library.switchLocation(from: old, to: next, categories: [.instructions], projects: []) {}
            try library.show([.skills], in: next, projects: [])
            #expect(!FileManager.default.fileExists(atPath: before.path))
            #expect(!FileManager.default.fileExists(atPath: old.root.appendingPathComponent(".cc-AI").path))
            #expect(try resolve(after).path == library.ai.resolvingSymlinksInPath().path)
        }
    }

    @Test func cloudEntryIsLocalAndLinksOnlyTheThreeStorageFolders() throws {
        try fixture { library, storage in
            try library.prepareCloudEntry(storage: storage)
            try library.prepareCloudEntry(storage: storage)
            for name in ["cc Inbox", "Pinned", "Snippets"] {
                let link = library.cloudEntry.appendingPathComponent(name)
                #expect(try resolve(link).path == storage.root.appendingPathComponent(name).resolvingSymlinksInPath().path)
                let target = storage.root.appendingPathComponent(name)
                #expect(library.folderAlias(to: target, in: library.cloudEntry)?.path == link.path)
                #expect(library.folderAlias(to: target, in: storage.root) == nil)
            }
            #expect(!FileManager.default.fileExists(atPath: storage.root.appendingPathComponent("AI").path))
            #expect(try storage.list().isEmpty)
        }
    }

    @Test func folderIconsIgnoreFilesAndAliasesToAnotherTarget() throws {
        try fixture { library, box in
            try library.prepareCloudEntry(storage: box)
            let name = box.inbox.lastPathComponent
            let other = library.home.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false)
            #expect(library.folderAlias(to: other, in: library.cloudEntry) == nil)
            let file = library.cloudEntry.appendingPathComponent(name)
            try FileManager.default.removeItem(at: file)
            try Data("personal".utf8).write(to: file)
            #expect(library.folderAlias(to: box.inbox, in: library.cloudEntry) == nil)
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
            let ai = try resolve(box.root.appendingPathComponent("AI"))
            #expect(library.folderAlias(to: library.ai, in: box.root)?.lastPathComponent == "AI")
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
            #expect(!files.fileExists(atPath: box.root.appendingPathComponent("AI").path))
            try library.show(chosen, in: box, projects: [project])
            #expect(try resolve(instruction).path == source.resolvingSymlinksInPath().path)
            #expect(try String(contentsOf: source, encoding: .utf8) == "private")
        }
    }

    @Test func existingFilesAndRedirectedDirectoriesArePreserved() throws {
        try fixture { library, box in
            let ai = box.root.appendingPathComponent("AI")
            try Data("personal".utf8).write(to: ai)
            #expect(throws: CCBoxError.self) { try library.show([.skills], in: box, projects: []) }
            #expect(try String(contentsOf: ai, encoding: .utf8) == "personal")
            let cloud = library.cloudEntry
            try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
            let link = cloud.appendingPathComponent("cc Inbox")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: box.inbox)
            #expect(throws: CCBoxError.self) { try library.prepareCloudEntry(storage: box) }
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == box.inbox.path)
        }
    }
}
