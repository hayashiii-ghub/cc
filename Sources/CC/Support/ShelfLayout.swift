import Foundation

enum ShelfLayout {
    static let width: CGFloat = 360
    static let headerHeight: CGFloat = 52
    static let footerHeight: CGFloat = 50
    static let iconColumns = 3
    static let iconRowHeight: CGFloat = 96
    static let rowHeight: CGFloat = 52
    static let listVerticalPadding: CGFloat = 6
    static let minimumHeight: CGFloat = headerHeight
    static let maximumHeight: CGFloat = 420

    static func size(itemCount: Int, showsIcons: Bool = false, footer: Bool = false, hasError: Bool = false) -> NSSize {
        let count = max(0, itemCount)
        let rows = showsIcons ? ceil(CGFloat(count) / CGFloat(iconColumns)) : CGFloat(count)
        let listHeight = rows > 0 ? listVerticalPadding * 2 + 1 + rows * (showsIcons ? iconRowHeight : rowHeight) : 0
        let contentHeight = headerHeight + (footer ? footerHeight : 0) + (hasError ? 126 : listHeight)
        return NSSize(width: width, height: min(max(contentHeight, minimumHeight), maximumHeight))
    }

    static func resizedFrame(_ frame: NSRect, size: NSSize) -> NSRect {
        return NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
    }
}
