@testable import LoomDesktop
@testable import LoomRenderer
import LoomCompiler
@testable import LoomUI
import XCTest

final class NextFieldStageTests: WindowStageTestCase {
    override var size: CGSize { CGSize(width: 200, height: 120) }

    private func fields(_ id: String, query: String = "", people: String = "[]") throws -> LoomView {
        let view = LoomView(document: try LoomCompiler.compile(#"""
        state first = ""
        state last = ""
        state log = ""
        state query = "\#(query)"
        VStack(spacing: 0) {
            TextField("First", text: $first).frame(width: 200, height: 40).id("first").onFocus { log = "\(log)first \(focused), " }
            TextField("Last", text: $last).frame(width: 200, height: 40).id("last").onFocus { log = "\(log)last \(focused), " }
            TokenField("Find", text: $query, tokens: \#(people), chrome: false).id("find").frame(height: 40).onChange { log = newValue }
        }
        """#), frame: window.root.bounds, trust: .app)
        window.root.addSubview(view)
        stageFrames(size, 2, step: 0.1)
        XCTAssertTrue(view.focusField(id: id))
        return view
    }

    private func write(_ text: String, session: @autoclosure () -> UInt32?) throws {
        stageFrames(size, 2, step: 0.5)
        typeText(0, session: try XCTUnwrap(session()), text: text)
        stageFrames(size, 1, step: 0.1)
    }

    func testAClickLeavesOneOwnerAndPlacesTheCaret() throws {
        let view = try fields("first"), page = try XCTUnwrap(view.surface as? Screen)
        try write("a", session: page.editorSession)
        for (y, text, values) in [(60, "b", ["a", "b"]), (60, "c", ["a", "bc"]), (20, "d", ["ad", "bc"])] as [(CGFloat, String, [String])] {
            stage.screen.click(CGPoint(x: 150, y: y))
            try write(text, session: page.editorSession)
            XCTAssertNil(page.painter.field)
            XCTAssertEqual(["first", "last"].map { view.runtime.value(of: $0)?.asString }, values)
        }
        XCTAssertEqual(view.runtime.value(of: "log"), .string("first true, first false, last true, last false, first true, "))
    }

    func testClickingAnEmptyQuery() throws { try check("", at: 0, expected: "b") }
    func testClickingAfterPeople() throws { try check("", at: 0, expected: "b", people: #"["Ada"]"#) }
    func testClickingBetweenLetters() throws { try check("al", at: 1, expected: "abl") }

    private func check(_ query: String, at index: Int, expected: String, people: String = "[]") throws {
        let host = TestRenderWindow()
        (host.screen, host.stage) = (stage.screen, stage)
        hold(RenderWindows.current, host) { RenderWindows.current = $0 }
        let view = try fields("find", query: query, people: people)
        stageFrames(size, 2, step: 0.5)
        let caret = try XCTUnwrap(stage.screen.caret(XCTUnwrap(host.field).session, index..<index))
        host.field = nil
        for kind: UInt32 in 1...2 { mouse(kind, Float(caret.midX), Float(caret.midY), 0, 1, 0) }
        try write("b", session: host.field?.session)
        XCTAssertEqual(host.field?.text, expected)
        XCTAssertEqual(view.runtime.value(of: "log"), .string(expected))
    }
}
