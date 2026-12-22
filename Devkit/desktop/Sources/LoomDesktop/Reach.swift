import Foundation
import LoomCore

final class Reach {
    struct Window {
        let left, top, right, bottom: CGFloat

        init?(_ visible: CGRect, in t: Affine) {
            guard t.isStraight, !visible.isNull, let back = t.inverse else { return nil }
            let area = back.bounds(visible.insetBy(dx: -61, dy: -61))
            (left, top, right, bottom) = (area.minX, area.minY, area.maxX, area.maxY)
        }

        init(around p: CGPoint) { (left, top, right, bottom) = (p.x - 1, p.y - 1, p.x + 1, p.y + 1) }

        func meets(_ area: CGRect) -> Bool { area.minX <= right && area.maxX >= left && area.minY <= bottom && area.maxY >= top }
    }

    private static let everything = CGRect(x: -1e12, y: -1e12, width: 2e12, height: 2e12)
    private var inner = CGRect.null
    private var area = CGRect.null

    static func rows(_ e: Element, _ children: [Element], in window: Window?) -> [Element] {
        guard let window, e.kind == .forEach, children.count > 16 else { return children }
        return children.filter { window.meets(area($0)) }
    }

    private static func area(_ e: Element) -> CGRect {
        let known = e.renderObject as? Reach
        if let known, !e.touched { return known.area }
        let reach = known ?? Reach()
        if known == nil || e.children.contains(where: \.touched) { reach.inner = content(e) }
        reach.area = extent(e, reach.inner)
        e.touched = false
        e.renderObject = reach
        return reach.area
    }

    private static func content(_ e: Element) -> CGRect {
        var all = CGRect.null
        for child in e.children {
            let area = extent(child, content(child))
            if child.touched { child.renderObject = nil }
            child.touched = false
            if !child.style.hidden { all = all.union(area) }
        }
        return all
    }

    private static func extent(_ e: Element, _ inner: CGRect) -> CGRect {
        if e.kind.isTransparent { return inner }
        let s = e.style
        let scrolls = e.kind.isScroll
        var local = CGRect(origin: .zero, size: e.frame.size)
        if !e.children.isEmpty {
            if !s.pathData.isEmpty || (scrolls && s.shadow != 0) {
                local = everything
            } else if s.shadow != 0 || !(s.clip || scrolls) {
                local = local.union(inner)
            }
        }
        let margin = spread(s)
        return Painter.pose(e).bounds(local.insetBy(dx: -margin, dy: -margin))
    }

    private static func spread(_ s: ElementStyle) -> CGFloat {
        guard case let .record(r) = s.shadowStyle else { return max(0, s.shadow) * 5 }
        let radius = r["radius"]?.asDouble ?? 6
        return CGFloat(abs(radius) * 5 + abs(r["x"]?.asDouble ?? 0) + abs(r["y"]?.asDouble ?? 0))
    }
}
