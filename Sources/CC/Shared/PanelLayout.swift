import Foundation

struct PanelLayout: Equatable {
    static let compact = PanelLayout(expanded: false)
    static let gap: CGFloat = 14

    let expanded: Bool
    var singlePaneSize: CGSize? = nil

    var listSize: CGSize {
        expanded ? CGSize(width: 412, height: 880) : CGSize(width: 342, height: 400)
    }

    func size(showsDetail: Bool) -> CGSize {
        if let singlePaneSize { return singlePaneSize }
        guard showsDetail else { return listSize }
        let detailWidth: CGFloat = expanded ? 436 : listSize.width
        return CGSize(width: listSize.width + Self.gap + detailWidth, height: listSize.height)
    }

    func listWidth(in width: CGFloat) -> CGFloat {
        min(listSize.width, (width * 0.49).rounded())
    }

    func dragHandle(at x: CGFloat, in frame: CGRect, listOffset: CGFloat) -> (pane: Pane, offset: CGFloat) {
        let width = listWidth(in: frame.width)
        if x >= listOffset, x < listOffset + width { return (.list, x - listOffset) }
        let onLeft = listOffset > 0
        return (.detail(onLeft: onLeft), x - (onLeft ? 0 : width + Self.gap))
    }

    struct Placement {
        let frame: CGRect
        var listOffset: CGFloat = 0
        var detailOnLeft: Bool { listOffset > 0 }
        var listAnchor: Anchor { .topLeft(CGPoint(x: frame.minX + listOffset, y: frame.maxY)) }
    }

    enum Pane {
        case list
        case detail(onLeft: Bool)
    }

    func placement(at anchor: Anchor, showsDetail: Bool, in visible: CGRect) -> Placement {
        let desired = size(showsDetail: showsDetail)
        let frame = anchor.frame(for: desired, in: visible)
        guard showsDetail, singlePaneSize == nil else {
            return Placement(frame: frame)
        }

        // Only the pane opposite the drag handle should switch sides.
        let width = listWidth(in: frame.width)
        let gripWidth: CGFloat
        let preferLeft: Bool
        switch anchor.pane {
        case .list:
            gripWidth = width
            preferLeft = false
        case .detail(let onLeft):
            gripWidth = frame.width - width - Self.gap
            preferLeft = onLeft
        }
        let grip = anchor.frame(for: CGSize(width: gripWidth, height: frame.height), in: visible)
        func candidate(detailOnLeft: Bool) -> (placement: Placement, shift: CGFloat) {
            let listOffset = detailOnLeft ? frame.width - width : 0
            let offset: CGFloat = switch anchor.pane {
            case .list: listOffset
            case .detail: detailOnLeft ? 0 : width + Self.gap
            }
            let x = grip.minX - offset
            let rect = Anchor.topLeft(CGPoint(x: x, y: grip.maxY)).frame(for: frame.size, in: visible)
            return (Placement(frame: rect, listOffset: listOffset), abs(rect.minX - x))
        }
        let preferred = candidate(detailOnLeft: preferLeft)
        guard preferred.shift > 0 else { return preferred.placement }
        let other = candidate(detailOnLeft: !preferLeft)
        return other.shift < preferred.shift ? other.placement : preferred.placement
    }

    enum Anchor {
        case menu(CGFloat, bottom: CGFloat? = nil)
        case pointer(CGPoint)
        case topLeft(CGPoint, pane: Pane = .list)

        var pane: Pane {
            if case .topLeft(_, let pane) = self { return pane }
            return .list
        }

        func frame(for desired: CGSize, in visible: CGRect) -> CGRect {
            var available = visible
            // An auto-hidden menu bar is not excluded from the screen's visible frame.
            if case .menu(_, let bottom?) = self {
                available.size.height = min(visible.maxY, bottom) - visible.minY
            }
            let bounds = available.insetBy(dx: 8, dy: 6)
            let size = CGSize(width: min(desired.width, bounds.width), height: min(desired.height, bounds.height))
            let x: CGFloat
            let top: CGFloat
            switch self {
            case .menu(let center, _):
                x = center - size.width / 2
                top = available.maxY - 4
            case .topLeft(let origin, _):
                x = origin.x
                top = origin.y
            case .pointer(let point):
                let gap: CGFloat = 12
                let fitsRight = point.x + gap + size.width <= bounds.maxX
                let fitsLeft = point.x - gap - size.width >= bounds.minX
                x = !fitsRight && fitsLeft ? point.x - gap - size.width : point.x + gap
                let fitsBelow = point.y - gap - size.height >= bounds.minY
                let fitsAbove = point.y + gap + size.height <= bounds.maxY
                top = !fitsBelow && fitsAbove ? point.y + gap + size.height : point.y - gap
            }
            let left = max(bounds.minX, min(x, bounds.maxX - size.width))
            let bottom = max(bounds.minY, min(top - size.height, visible.maxY - 4 - size.height))
            return CGRect(origin: CGPoint(x: left.rounded(), y: bottom.rounded()), size: size)
        }
    }
}
