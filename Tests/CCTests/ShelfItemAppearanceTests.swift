import Foundation
import Testing
@testable import CC

struct ShelfItemAppearanceTests {
    @Test func distinguishesTheSameFilenameByItsParentFolder() {
        let draft = ShelfItem(kind: .file, title: "Short", detail: "", url: URL(fileURLWithPath: "/Projects/Drafts/Proposal.pdf"))
        let final = ShelfItem(kind: .file, title: "Short", detail: "", url: URL(fileURLWithPath: "/Projects/Final/Proposal.pdf"))
        #expect(ShelfItemAppearance(item: draft).title == "Proposal.pdf")
        #expect(ShelfItemAppearance(item: draft).subtitle == "自分 · PDF · Drafts")
        #expect(ShelfItemAppearance(item: final).subtitle == "自分 · PDF · Final")
        #expect(ShelfItemAppearance(item: draft).help.contains("/Projects/Drafts/Proposal.pdf"))
    }

    @Test func hidesTheInternalInboxPathFromImportedFileDetails() {
        let item = ShelfItem(kind: .image, title: "image.png", detail: "Imported from Drop", url: URL(fileURLWithPath: "/cc/Inbox/private-id/image.png"), isManagedFile: true)
        #expect(ShelfItemAppearance(item: item).subtitle == "自分 · PNG")
        #expect(ShelfItemAppearance(item: item).visibleSubtitle == nil)
        #expect(ShelfItemAppearance(item: item).title == "image.png")
    }

    @Test func describesLinksTextAndFolders() {
        let link = ShelfItem(kind: .link, title: "Reference", detail: "", url: URL(string: "https://example.com/reference"))
        let text = ShelfItem(kind: .text, title: "Note", detail: "", text: "cc:")
        let folder = ShelfItem(kind: .folder, title: "References", detail: "", url: URL(fileURLWithPath: "/Projects/References", isDirectory: true))
        #expect(ShelfItemAppearance(item: link).subtitle == "自分 · リンク · /reference")
        #expect(ShelfItemAppearance(item: text).subtitle == "自分 · 3字")
        #expect(ShelfItemAppearance(item: text).visibleSubtitle == nil)
        #expect(ShelfItemAppearance(item: folder).subtitle == "自分 · フォルダ · Projects")
    }

    @Test func distinguishesLinksOnTheSameWebsite() {
        let first = ShelfItem(kind: .link, title: "example.com", detail: "", url: URL(string: "https://example.com/first"))
        let second = ShelfItem(kind: .link, title: "example.com", detail: "", url: URL(string: "https://example.com/second"))
        #expect(ShelfItemAppearance(item: first).subtitle != ShelfItemAppearance(item: second).subtitle)
    }
    @Test func keepsNotesButHidesTheManualDestinationOnRequests() {
        var item = ShelfItem(kind: .text, title: "要約して", detail: "", text: "要約して", note: " 手動 ")
        #expect(ShelfItemAppearance(item: item).visibleSubtitle == "手動")
        item.handoff = .init(.request, id: item.id, label: "手動")
        let request = ShelfItemAppearance(item: item)
        #expect(request.visibleSubtitle == nil)
        #expect(request.help == "自分 · 4字\n要約して")
        item.note = "Rex"
        #expect(ShelfItemAppearance(item: item).visibleSubtitle == "Rex")
    }

    @Test func showsTheAgentAndItsShortExplanation() {
        let item = ShelfItem(kind: .text, title: "Draft", detail: "", text: "Full content", source: "codex", note: "Revised introduction")
        let appearance = ShelfItemAppearance(item: item)
        #expect(appearance.visibleSubtitle == "Codex · Revised introduction")
        #expect(appearance.help.contains("12字"))
    }

    @Test(arguments: [
        ("human", "自分"),
        ("codex", "Codex"),
        ("claude", "Claude Code"),
        ("antigravity", "Antigravity"),
        ("grok", "Grok Build"),
        ("grok-build", "Grok Build"),
        ("grokbot", "Grokbot"),
        ("Research Bot", "Research Bot"),
        ("調査アシスタント", "調査アシスタント")
    ])
    func showsWhoAddedTheItem(source: String, displayName: String) {
        let item = ShelfItem(kind: .text, title: "Draft", detail: "", text: "Content", source: source)
        let appearance = ShelfItemAppearance(item: item)
        #expect(appearance.subtitle == "\(displayName) · 7字")
        #expect(appearance.help.hasPrefix("\(displayName) · "))
        if source != "human" {
            #expect(appearance.visibleSubtitle == displayName)
        }
    }

}
