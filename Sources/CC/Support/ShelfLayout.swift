import Foundation

typealias ShelfLayout = PanelLayout

extension ShelfLayout {
    static let headerHeight: CGFloat = 86
    static let iconColumns = 3
    static let iconRowHeight: CGFloat = 86
    static let listVerticalPadding: CGFloat = 4

    init(expanded: Bool, imageEditor: Bool) {
        self.init(expanded: expanded, singlePaneSize: imageEditor ? CGSize(width: 800, height: 560) : nil)
    }

    struct UndoPlacement: Equatable {
        enum Edge { case top, bottom, inside }
        static let barHeight: CGFloat = 38
        let frame: CGRect
        let edge: Edge

        init(list: CGRect, visible: CGRect) {
            let height = Self.barHeight
            let overlap: CGFloat = 22
            let width = max(0, list.width - 14)
            let x = list.minX + 7
            if list.maxY + height <= visible.maxY {
                edge = .top
                frame = CGRect(x: x, y: list.maxY - overlap, width: width, height: height + overlap)
            } else if list.minY - height >= visible.minY {
                edge = .bottom
                frame = CGRect(x: x, y: list.minY - height, width: width, height: height + overlap)
            } else {
                edge = .inside
                frame = CGRect(x: x, y: list.minY + 4, width: width, height: height)
            }
        }
    }
}
