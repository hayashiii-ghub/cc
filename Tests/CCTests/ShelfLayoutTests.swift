import Foundation
import Testing
@testable import CC

struct ShelfLayoutTests {
    @Test func undoFollowsTheListAndAvoidsBothScreenEdges() {
        let visible = CGRect(x: -1200, y: -100, width: 1200, height: 900)
        for (height, y, edge) in [(400, 10, ShelfLayout.UndoPlacement.Edge.top),
                                  (400, 398, .bottom), (880, -90, .inside)] {
            let list = CGRect(x: -900, y: y, width: 342, height: height)
            let bar = ShelfLayout.UndoPlacement(list: list, visible: visible)
            #expect(bar.edge == edge)
            #expect(bar.frame.midX == list.midX && visible.contains(bar.frame))
            if edge == .inside { #expect(list.contains(bar.frame)) }
        }
    }

    @Test func pointerAndMenuKeepTheListInPlaceWhenDetailsOpenNearEitherEdge() {
        let screen = CGRect(x: -1600, y: -210, width: 1600, height: 1000)
        for expanded in [false, true] {
            let layout = ShelfLayout(expanded: expanded)
            for x in [screen.minX + 24, screen.maxX - 24] {
                for anchor in [ShelfLayout.Anchor.pointer(CGPoint(x: x, y: 540)), .menu(x)] {
                    let list = layout.placement(at: anchor, showsDetail: false, in: screen)
                    let both = layout.placement(at: anchor, showsDetail: true, in: screen)
                    #expect(screen.contains(both.frame))
                    #expect(both.detailOnLeft == (x > screen.midX))
                    #expect(both.frame.minX + both.listOffset == list.frame.minX)
                    #expect(both.frame.maxY == list.frame.maxY)
                    #expect(list.listOffset == 0)
                }
            }
        }
    }

    @Test func draggingAcrossTheRightBoundaryFlipsOnlyTheDetail() {
        let screen = CGRect(x: 1240, y: 50, width: 1500, height: 1100)
        for expanded in [false, true] {
            let layout = ShelfLayout(expanded: expanded)
            let lastRight = screen.maxX - 8 - layout.size(showsDetail: true).width
            for x in [lastRight, lastRight + 1, screen.maxX - layout.listSize.width - 8, lastRight - 10] {
                let anchor = ShelfLayout.Anchor.topLeft(CGPoint(x: x, y: 1030))
                let both = layout.placement(at: anchor, showsDetail: true, in: screen)
                #expect(both.detailOnLeft == (x > lastRight))
                #expect(both.frame.minX + both.listOffset == x)
                #expect(both.frame.maxY == 1030)
                #expect(screen.contains(both.frame))
            }
        }
    }

    @Test func draggingTheEditorKeepsItsTitleUnderThePointer() {
        let screen = CGRect(x: 0, y: 0, width: 1600, height: 1100)
        for expanded in [false, true] {
            let layout = ShelfLayout(expanded: expanded)
            let offset = layout.listSize.width + ShelfLayout.gap
            let width = layout.size(showsDetail: true).width - offset
            for startOnLeft in [true, false] {
                for x in [8, 570, screen.maxX - width - 8] {
                    let anchor = ShelfLayout.Anchor.topLeft(CGPoint(x: x, y: 1000), pane: .detail(onLeft: startOnLeft))
                    let both = layout.placement(at: anchor, showsDetail: true, in: screen)
                    #expect(both.frame.minX + (both.detailOnLeft ? 0 : offset) == x)
                    #expect(screen.contains(both.frame))
                    if x == 570 { #expect(both.detailOnLeft == startOnLeft) }
                }
            }
        }
    }

    @Test func narrowDisplaysAndStandaloneImageEditorStayOnScreen() {
        let screen = CGRect(x: -740, y: 100, width: 740, height: 520)
        let expanded = ShelfLayout(expanded: true)
        let editor = ShelfLayout(expanded: false, imageEditor: true)
        for x in stride(from: screen.minX - 100, through: screen.maxX + 100, by: 25) {
            let anchor = ShelfLayout.Anchor.topLeft(CGPoint(x: x, y: 860))
            let both = expanded.placement(at: anchor, showsDetail: true, in: screen)
            let image = editor.placement(at: anchor, showsDetail: true, in: screen)
            #expect(screen.contains(both.frame))
            #expect(screen.contains(image.frame))
            #expect(!image.detailOnLeft)
            if both.detailOnLeft {
                #expect(both.listOffset + expanded.listWidth(in: both.frame.width) == both.frame.width)
            }
        }
    }

    @Test func shortcutOpensBesidePointerAndStaysWithinTheSameDisplay() {
        let screen = CGRect(x: -1600, y: -210, width: 1600, height: 1000)
        let size = ShelfLayout(expanded: false).size(showsDetail: true)
        let anchor = ShelfLayout.Anchor.pointer(CGPoint(x: -1400, y: 570))
        let frame = anchor.frame(for: size, in: screen)
        #expect(frame.minX == -1388 && frame.maxY == 558)
        let taller = anchor.frame(for: CGSize(width: 800, height: 560), in: screen)
        #expect(taller.minX == frame.minX && taller.maxY == frame.maxY)
        let corner = ShelfLayout.Anchor.pointer(CGPoint(x: -21, y: -179)).frame(for: size, in: screen)
        #expect(corner.maxX == -33 && corner.minY == -167)
        for origin in [screen.origin, CGPoint(x: -800, y: 300), CGPoint(x: -2, y: 790)] {
            let anchor = ShelfLayout.Anchor.pointer(origin)
            #expect(screen.contains(anchor.frame(for: size, in: screen)))
            #expect(screen.contains(anchor.frame(for: CGSize(width: 2500, height: 2048), in: screen)))
        }
        let menu = ShelfLayout.Anchor.menu(-800).frame(for: size, in: screen)
        #expect(menu.midX == -800 && menu.maxY == screen.maxY - 4)
    }

    @Test func onlyTheDetailWidthChangesWhenOpeningSettingsOnAnEmptyShelf() {
        let layout = ShelfLayout(expanded: false)
        #expect(layout.listSize == CGSize(width: 342, height: 400))
        #expect(layout.size(showsDetail: false) == layout.listSize)
        #expect(layout.size(showsDetail: true) == CGSize(width: 698, height: 400))
    }

    @Test func expansionGrowsBothPanesWithoutChangingTheirHeightIndependently() {
        let regular = ShelfLayout(expanded: false)
        let large = ShelfLayout(expanded: true)
        #expect(large.listSize.width > regular.listSize.width)
        #expect(large.listSize.height > regular.listSize.height)
        #expect(large.size(showsDetail: false) == large.listSize)
        #expect(large.size(showsDetail: true).height == large.listSize.height)
        #expect(large.size(showsDetail: true).width - large.listSize.width >
                regular.size(showsDetail: true).width - regular.listSize.width)
    }

    @Test func expansionFitsInsideTheVisibleScreen() {
        let screen = CGRect(x: -1280, y: 100, width: 1280, height: 720)
        let anchor = ShelfLayout.Anchor.topLeft(CGPoint(x: -1080, y: 712))
        let size = ShelfLayout(expanded: true).size(showsDetail: true)
        let panel = anchor.frame(for: size, in: screen)
        #expect(screen.contains(panel))
        #expect(panel.width == size.width)
        #expect(panel.height == screen.height - 12)
    }

    @Test func resizingKeepsTheDraggedTopLeftCornerWhenThereIsRoom() {
        let screen = CGRect(x: -1400, y: 0, width: 1400, height: 1100)
        let anchor = ShelfLayout.Anchor.topLeft(CGPoint(x: -1200, y: 1000))
        for expanded in [false, true] {
            for detail in [false, true] {
                let size = ShelfLayout(expanded: expanded).size(showsDetail: detail)
                let frame = anchor.frame(for: size, in: screen)
                #expect(frame.minX == -1200 && frame.maxY == 1000)
                #expect(frame.size == size)
            }
        }
    }
}
