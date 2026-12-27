#if os(Linux) || os(Windows)
@testable import LoomDesktop
@testable import LoomRenderer
import CLoomHost
import LoomCompiler
import LoomCore
import LoomNavigation
@testable import LoomUI
import XCTest

final class ReloadPlaceTests: LayerWindowTestCase {
    private var view: LoomView!

    private static func source(title: String = "Name", field: Bool = true, rows: String = "range(200) key i") -> String {
        let key = rows.components(separatedBy: " key ").last ?? "i"
        return """
        state draft = "hello world"
        VStack(spacing: 0) {
            \(field ? "TextField(\"\(title)\", text: $draft).id(\"name\").frame(width: 200, height: 30)" : "Rect().frame(width: 200, height: 30)")
            ScrollView { List(spacing: 0) { for i in \(rows) { Rect().frame(width: 200, height: 20).id("r\\(\(key))") } } }.frame(width: 200, height: 100).id("feed")
            Scroll { Rect().frame(width: 40, height: 400) }.frame(width: 40, height: 40).id("side")
            ScrollView(.horizontal) { HStack(spacing: 0) { for n in range(20) key n { Rect().frame(width: 40, height: 20) } } }.frame(width: 100, height: 20).id("strip")
        }
        """
    }

    override func setUp() {
        super.setUp()
        size = CGSize(width: 300, height: 300)
        hold(Desktop.drawsFrames, true) { Desktop.drawsFrames = $0 }
        hold(Screen.isWindowActive, { true }) { Screen.isWindowActive = $0 }
        addTeardownBlock { [unowned self] in view = nil }
    }

    private func open(_ source: String) throws {
        view = LoomView(document: try LoomCompiler.compile(source), context: LoomUIContext(theme: .light, localize: { $0 }), frame: CGRect(origin: .zero, size: size), trust: .app)
        try openWindow("Reload", with: view)
        draw()
    }

    private func draw() {
        for _ in 0..<3 {
            stage.draw(in: size)
        }
    }

    private func reload(_ source: String, in changed: LoomView? = nil) throws {
        let changed: LoomView = changed ?? view
        changed.reload(context: changed.context, document: try LoomCompiler.compile(source))
        draw()
    }

    private func element(_ id: String) throws -> Element { try XCTUnwrap(view.element(id: id)) }
    private func field() throws -> Field { try XCTUnwrap((view.surface as? Screen)?.painter.field) }

    private func scrollEverything() throws {
        view.scroll(try element("feed"), toOffset: 1005, animated: false)
        view.scroll(try element("side"), toOffset: 100, animated: false)
        view.scroll(try element("strip"), byX: 120)
        draw()
    }

    private func offsets() throws -> [CGFloat] {
        [try element("feed").scrollOffset.y, try element("side").scrollOffset.y, try element("strip").scrollOffset.x]
    }

    func testANewDocumentKeepsTheShownRowAndTheOtherScrolls() throws {
        try open(Self.source())
        try scrollEverything()
        let before = try offsets()
        XCTAssertEqual(before, [1005, 100, 120])
        try reload(Self.source(rows: "range(205) key i - 5"))
        XCTAssertEqual(try offsets(), [1105, 100, 120])
    }

    func testANewDocumentKeepsTheFocusedFieldWithItsCaretAndSelection() throws {
        try open(Self.source())
        for selection in [2..<5, 3..<3] {
            XCTAssertTrue(view.focusField(id: "name"))
            draw()
            try field().edit.select(selection)
            draw()
            try reload(Self.source(title: "Full name \(selection.count)"))
            let edited = try field()
            XCTAssertEqual(view.focusedFieldId, "name")
            XCTAssertTrue(edited.element === view.element(id: "name"))
            XCTAssertEqual(edited.edit.selection, selection)
        }
    }

    func testARowAndAFieldThatAreGoneLeaveTheStartAndNoFocus() throws {
        try open(Self.source())
        XCTAssertTrue(view.focusField(id: "name"))
        try scrollEverything()
        try reload(Self.source(field: false, rows: "range(100) key i + 500"))
        XCTAssertNil(view.focusedFieldId)
        XCTAssertNil((view.surface as? Screen)?.painter.field)
        XCTAssertEqual(try offsets(), [0, 100, 120])
    }

    func testAReloadInTheMiddleOfAScrollEndsWhereTheScrollWasGoing() throws {
        try open(Self.source())
        var ended: [Bool] = []
        view.scroll(try element("feed"), toOffset: 1005, animated: true, duration: 10, timing: .named("linear")) { ended.append($0) }
        try reload(Self.source(title: "Full name"))
        XCTAssertEqual(try element("feed").scrollOffset.y, 1005)
        XCTAssertEqual(ended, [false])
    }

    func testPinsStayBesideTheRowsOfAnotherViewThroughNewDocuments() throws {
        func photos(_ width: Int) -> String {
            "ZStack(alignment: .topLeading) { for run in range(3) key run { Rect().frame(width: \(width), height: 36).rowPin(from: run * 5, to: run * 5 + 3, line: 10, edge: .bottom).id(\"p\\(run)\") } }.fillWidth().fillHeight()"
        }
        try open(Self.source())
        let pins = LoomView(document: try LoomCompiler.compile(photos(36)), context: view.context, frame: window.root.bounds, trust: .app)
        window.root.addSubview(pins)
        func check(_ tops: [CGFloat], travel: CGFloat = 0, _ message: String) throws {
            let screen = try XCTUnwrap(pins.surface as? Screen), shown = try ["p0", "p1", "p2"].map { try XCTUnwrap(pins.element(id: $0)) }
            XCTAssertEqual(shown.map { screen.window($0).apply(.zero).y }, tops, message)
            let pose = screen.painter.rowPins?.pose(of: shown[0], at: screen.painter.time)?.shift, rest = screen.painter.rowPins?.shift(of: shown[0])
            XCTAssertEqual((pose ?? 0) - (rest ?? 0), travel, accuracy: 0.5, message)
        }
        for (list, held, places) in [(view, false, [69, 139, 225]), (view, true, [69, 139, 225]), (nil, false, [0, 0, 0])] as [(LoomView?, Bool, [CGFloat])] {
            pins.pinRows(to: list)
            for (index, order) in [[pins], [view!], [pins, view!], [view!, pins]].enumerated() {
                let message = "\(places) \(held) \(index)"
                view.scroll(try element("feed"), toOffset: 0, animated: false)
                draw()
                if held { pins.holdRowPins() }
                view.scroll(try element("feed"), toOffset: 60, animated: false)
                for changed in order {
                    try reload(changed === pins ? photos(index) : Self.source(title: "\(index)"), in: changed)
                    try check(held ? [129, 185, 285] : places, message)
                }
                pins.surface.releaseRowPins(duration: 1000, timing: .named("linear"))
                draw()
                try check(places, travel: held ? 60 : 0, message)
            }
        }
        pins.pinRows(to: view)
        weak var closed = view
        view.removeFromSuperview()
        view = nil
        draw()
        XCTAssertNil(closed)
        try reload(photos(36), in: pins)
        try check([0, 0, 0], "closed")
    }

    func testAHiddenViewKeepsItsPlaceThroughANewDocument() throws {
        try open(Self.source())
        try scrollEverything()
        view.isHidden = true
        draw()
        try reload(Self.source(title: "Full name"))
        view.isHidden = false
        draw()
        XCTAssertEqual(try offsets(), [1005, 100, 120])
    }
}
#endif
