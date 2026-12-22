import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
@testable import CC

@MainActor
struct FinderSelectionImportTests {
    @Test func convertsAppleEventListItemsWithoutJoiningPaths() {
        let descriptor = NSAppleEventDescriptor.list()
        descriptor.insert(NSAppleEventDescriptor(string: "file:///tmp/first%20item.md"), at: 1)
        descriptor.insert(NSAppleEventDescriptor(string: "file:///tmp/line%0Abreak.html"), at: 2)
        descriptor.insert(NSAppleEventDescriptor(string: "https://example.com/"), at: 3)

        let urls = FinderSelectionReader.fileURLs(from: descriptor)

        #expect(urls.map(\.path) == ["/tmp/first item.md", "/tmp/line\nbreak.html"])
    }

    @Test func copyPanelHandsAliasesToTheTransferValidatorUnresolved() {
        #expect(!BoxController().copyPanel().resolvesAliases)
    }

    @Test func enablesGlobalShortcutOnlyWhileFinderIsFrontmost() {
        #expect(FinderShortcutAvailability.isEnabled(
            frontmostBundleIdentifier: FinderSelectionReader.finderBundleIdentifier
        ))
        #expect(!FinderShortcutAvailability.isEnabled(
            frontmostBundleIdentifier: "com.apple.TextEdit"
        ))
        #expect(!FinderShortcutAvailability.isEnabled(frontmostBundleIdentifier: nil))
    }

    @Test func matchesOnlyTheRegisteredShortcutIdentifier() {
        let addSelection = FinderShortcut.addFinderSelection
        let openFolder = FinderShortcut.openFolder

        #expect(addSelection.identifier.id != openFolder.identifier.id)
        #expect(addSelection.matches(addSelection.identifier))
        #expect(!addSelection.matches(openFolder.identifier))
        #expect(openFolder.matches(openFolder.identifier))
        #expect(!openFolder.matches(addSelection.identifier))
    }
}
