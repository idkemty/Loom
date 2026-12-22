import Foundation
import LoomCompiler
import LoomCore
import XCTest
@testable import LoomDesktop

final class ReachTests: XCTestCase {
    private final class Measurer: TextMeasurer {
        func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize { CGSize(width: min(maxWidth, 40), height: 14) }
        func imageSize(_ element: Element) -> CGSize { CGSize(width: 10, height: 10) }
    }

    private let viewport = CGRect(x: 0, y: 0, width: 300, height: 400)

    private func collect(_ e: Element, _ outer: Affine, _ found: inout Set<ObjectIdentifier>, choose: (Element, Affine) -> [Element]) {
        var t = outer
        if !e.kind.isTransparent {
            t = Painter.pose(e).then(outer)
            if e.children.isEmpty, t.bounds(CGRect(origin: .zero, size: e.frame.size)).insetBy(dx: -60, dy: -60).intersects(viewport) { found.insert(ObjectIdentifier(e)) }
            if e.kind.isScroll { t = Affine.translation(-Double(e.scrollOffset.x), -Double(e.scrollOffset.y)).then(t) }
        }
        for child in choose(e, t) { collect(child, t, &found, choose: choose) }
    }

    private func row(_ id: Int, _ random: inout SystemRandomNumberGenerator) -> Value {
        .record(LoomRecord(["id": .int(id), "at": .int(Int.random(in: 0..<20, using: &random)), "far": .int(Int.random(in: -4000...4000, using: &random)),
                            "scale": .double(Double.random(in: 0.5...1.5, using: &random)), "height": .int(Int.random(in: 2...30, using: &random))]))
    }

    func testCulledRowsNeverHideAVisibleElement() throws {
        let document = try LoomCompiler.compile("""
        state rows = []
        ScrollView {
            List(spacing: 4) {
                for row in rows key row.id {
                    VStack(spacing: 2) {
                        Text("Row")
                        for n in range(20) key n {
                            Rect().frame(width: 30, height: row.height).offset(x: 0, y: n == row.at ? row.far : 0)
                        }
                    }.scale(row.scale)
                }
            }
        }.fillWidth().fillHeight()
        """)
        var random = SystemRandomNumberGenerator()
        var rows = (0..<60).map { row($0, &random) }
        let session = LoomLayoutSession(document: document, state: ["rows": .list(rows)], measurer: Measurer(), trust: .app)
        for step in 0..<120 {
            let root = session.layout(in: viewport.size)
            var scroll: Element?
            root.forEachDescendant { if $0.kind == .scroll { scroll = $0 } }
            if root.kind == .scroll { scroll = root }
            let view = try XCTUnwrap(scroll)
            view.scrollOffset.y = CGFloat.random(in: 0...max(1, view.maxScrollOffset), using: &random)
            var all = Set<ObjectIdentifier>(), kept = Set<ObjectIdentifier>(), visited = 0
            collect(root, Affine(), &all) { e, _ in Painter.children(e) }
            collect(root, Affine(), &kept) { e, t in
                let shown = Reach.rows(e, Painter.children(e), in: Reach.Window(self.viewport, in: t))
                visited += shown.count
                return shown
            }
            XCTAssertEqual(all, kept, "step \(step)")
            XCTAssertLessThan(visited, root.subtreeCount, "step \(step)")
            let index = Int.random(in: 0..<rows.count, using: &random)
            switch step % 4 {
            case 0: rows[index] = row(index + 1000 * step, &random)
            case 1: rows.insert(row(index + 1000 * step, &random), at: 0)
            case 2: rows.remove(at: index)
            default:
                guard let id = rows[index].fields?["id"]?.asInt else { return XCTFail("no id") }
                rows[index] = row(id, &random)
            }
            session.runtime.set("rows", .list(rows))
        }
    }
}
