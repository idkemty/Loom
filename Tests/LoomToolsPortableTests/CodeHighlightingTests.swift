import Foundation
import LoomCompiler
@testable import LoomTools
import XCTest

final class CodeHighlightingTests: XCTestCase {
    private struct Page {
        var text: String
        let language: LoomCodeLanguage
        var highlighting = CodeHighlighting()
        var lines = LineOffsetIndex()
        var kinds: [LoomCodeToken.Kind?] = []

        init(_ text: String, _ language: LoomCodeLanguage) {
            self.text = text
            self.language = language
            start()
        }

        mutating func start() {
            lines.rebuild(text)
            kinds = []
            paint(highlighting.full(text, language: language, libraries: ["ui"]))
        }

        mutating func paint(_ pass: CodeHighlighting.Pass) {
            if kinds.isEmpty { kinds = Array(repeating: nil, count: text.utf16.count) }
            for index in pass.range.location..<NSMaxRange(pass.range) { kinds[index] = nil }
            for token in pass.tokens {
                for index in token.range.location..<NSMaxRange(token.range) { kinds[pass.range.location + index] = token.kind }
            }
        }

        mutating func replace(_ range: NSRange, with new: String) {
            text = (text as NSString).replacingCharacters(in: range, with: new)
            let added = new.utf16.count
            kinds.replaceSubrange(range.location..<NSMaxRange(range), with: Array(repeating: nil, count: added))
            highlighting.edited(NSRange(location: range.location, length: added), delta: added - range.length)
        }

        mutating func edit() -> CodeHighlighting.Pass? {
            let pass = highlighting.edit(text, language: language, libraries: ["ui"], lines: &lines)
            if let pass { paint(pass) }
            return pass
        }
    }

    private func check(_ source: String, _ language: LoomCodeLanguage, _ edits: [(String, String)], incremental: [Bool], line: UInt = #line) throws {
        var page = Page(source, language)
        for ((old, new), expected) in zip(edits, incremental) {
            let range = (page.text as NSString).range(of: old)
            guard range.location != NSNotFound else { return XCTFail("Missing \(old)", line: line) }
            page.replace(range, with: new)
            let pass = page.edit()
            XCTAssertEqual(pass != nil, expected, "\(old) -> \(new)", line: line)
            if pass == nil { page.start() }
            let fresh = Page(page.text, language)
            XCTAssertEqual(page.kinds, fresh.kinds, "\(old) -> \(new)", line: line)
            XCTAssertEqual(page.lines.starts, fresh.lines.starts, line: line)
            XCTAssertEqual(page.lines.totalLength, fresh.lines.totalLength, line: line)
        }
    }

    func testLoomEditsPaintTheSameAsAFreshPage() throws {
        let source = "import ui\nstate tick = 0\nfunc label(x) = \"v \\(x)\" // note 👩🏽‍💻\nVStack {\n    Text(label(tick))\n}\n"
        try check(source, .loom, [("tick = 0", "tock = 0"), ("tock = 0", "tick = 0"), ("// note", "/* note"), ("/* note", "// note"),
                                  ("\"v", "v"), ("(x)\"", "(x)\" \""), ("state tick = 0\n", ""), ("Text", "ui.badge")],
                  incremental: Array(repeating: true, count: 8))
    }

    func testALoomEditPaintsOnlyWhatChanged() throws {
        var page = Page("state a = 1\nText(\"one\")\nText(\"two\")\n", .loom)
        page.replace((page.text as NSString).range(of: "one"), with: "once")
        let pass = try XCTUnwrap(page.edit())
        XCTAssertEqual((page.text as NSString).substring(with: pass.range), "\"once\"")
        XCTAssertEqual(pass.tokens, [LoomCodeToken(kind: .string, range: NSRange(location: 0, length: 6))])
    }

    func testJSONEditsPaintOneLineUntilLinesDependOnEachOther() throws {
        try check("{\r\n  \"name\": \"Café\",\n  \"on\": true,\n  \"n\": -1.5e3\n}\n", .json,
                  [("Café", "👋"), ("true", "null"), ("\"name\":", "\"title\" "), ("null,\n", "null,\n\n"), ("\"on\"", "\"on\\\n"), ("null", "false")],
                  incremental: [true, true, true, false, false, false])
    }

    func testTwoEditsAtOnceStartJSONOver() {
        var page = Page("[1, 2]\n[3, 4]\n", .json)
        page.replace(NSRange(location: 1, length: 1), with: "10")
        page.replace(NSRange(location: 9, length: 1), with: "30")
        XCTAssertNil(page.edit())
    }

    func testPlainTextHasNoTokens() {
        var page = Page("true \"text\"", .plain)
        XCTAssertEqual(page.kinds.compactMap { $0 }, [])
        page.replace(NSRange(location: 0, length: 4), with: "false")
        XCTAssertNil(page.edit())
    }

    func testNamesAreReadByTheirPlace() {
        func kinds(_ text: String) -> [String: LoomCodeToken.Kind] {
            Dictionary(CodeClassifier.tokens(text, language: .loom, libraries: ["ui"]).map { ((text as NSString).substring(with: $0.range), $0.kind) }) { first, _ in first }
        }
        let found = kinds("state open = 1\nui.show(open)\nText(row.title).font(.large)")
        XCTAssertEqual(found["ui"], .library)
        XCTAssertEqual(found["show"], .member)
        XCTAssertEqual(found["open"], .state)
        XCTAssertEqual(found["title"], .member)
        XCTAssertNil(found["row"])
    }

    func testDiagnosticsWithoutALineStayOutOfTheGutter() {
        let gutter = CodeDiagnosticGutter([
            LoomCodeDiagnostic(line: 2, column: 0, message: "warning", isError: false),
            LoomCodeDiagnostic(line: 0, column: 1, message: "global"),
            LoomCodeDiagnostic(line: 2, column: 1, message: "error"),
            LoomCodeDiagnostic(line: 1, column: 1, message: "other", isError: false),
        ], in: "a\nText(b)\n")
        XCTAssertEqual(gutter.marks.map(\.message), ["warning", "error", "other"])
        XCTAssertEqual(gutter.errorLine, 2)
        XCTAssertEqual(gutter.lines, [1: false, 2: true])
        XCTAssertNil(CodeDiagnosticGutter([], in: "").errorLine)
    }

    func testChangedLinesAndImports() {
        XCTAssertEqual(CodeText.changedLines(from: "a\nb\nc", to: "a\nx\nc"), [2])
        XCTAssertEqual(CodeText.changedLines(from: "a\nb\nc", to: "a\nc"), [2])
        XCTAssertEqual(CodeText.changedLines(from: "a", to: "a"), [])
        XCTAssertTrue(CodeText.imports("  import ui\r\nText(1)", library: "ui"))
        XCTAssertFalse(CodeText.imports("import uikit", library: "ui"))
    }

    func testAnEditInsideOneLineMovesTheLinesAfterIt() {
        var lines = LineOffsetIndex()
        lines.rebuild("ab\ncd\nef")
        XCTAssertTrue(lines.applyEdit(range: NSRange(location: 3, length: 1), replacement: "é__", newLength: 10))
        XCTAssertEqual(lines.starts, [0, 3, 8])
        XCTAssertTrue(lines.mayContainNonASCII)
        XCTAssertEqual(lines.lineAndColumn(forOffset: 9).line, 3)
        XCTAssertEqual(lines.lineAndColumn(forOffset: 9).column, 2)
        XCTAssertFalse(lines.applyEdit(range: NSRange(location: 0, length: 3), replacement: "", newLength: 7))
        XCTAssertFalse(lines.applyEdit(range: NSRange(location: 0, length: 0), replacement: "\n", newLength: 11))
    }
}
