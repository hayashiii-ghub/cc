import Foundation
import Testing
@testable import CC

struct ShelfLayoutTests {
    @Test func emptyShelfIsOnlyTheToolbar() {
        #expect(ShelfLayout.size(itemCount: 0) == NSSize(width: 360, height: 52))
        #expect(ShelfLayout.size(itemCount: 1).height == 117)
        #expect(ShelfLayout.size(itemCount: -1).height == 52)
        #expect(ShelfLayout.size(itemCount: 1, footer: true).height == 167)
        #expect(ShelfLayout.size(itemCount: 0, hasError: true).height > 52)
    }

    @Test func heightGrowsWithRowsAndStopsAtTheScrollLimit() {
        #expect(ShelfLayout.size(itemCount: 2).height == 169)
        #expect(ShelfLayout.size(itemCount: 4).height == 273)
        #expect(ShelfLayout.size(itemCount: 7).height == 420)
        #expect(ShelfLayout.size(itemCount: 100).height == 420)
    }

    @Test func iconGridAddsHeightOnlyWhenStartingANewRow() {
        #expect(ShelfLayout.size(itemCount: 0, showsIcons: true).height == 52)
        #expect(ShelfLayout.size(itemCount: 1, showsIcons: true).height == 161)
        #expect(ShelfLayout.size(itemCount: 3, showsIcons: true).height == 161)
        #expect(ShelfLayout.size(itemCount: 4, showsIcons: true).height == 257)
        #expect(ShelfLayout.size(itemCount: 12, showsIcons: true).height == 420)
    }

    @Test func resizingKeepsTheMenuBarAnchorFixed() {
        var frame = NSRect(x: -450, y: 1_000, width: 360, height: 180)
        let top = frame.maxY
        for count in [0, 2, 4, 7, 1] {
            frame = ShelfLayout.resizedFrame(frame, size: ShelfLayout.size(itemCount: count))
            #expect(frame.maxY == top)
            #expect(frame.minX == -450)
            #expect(frame.size == ShelfLayout.size(itemCount: count))
        }
    }
}
