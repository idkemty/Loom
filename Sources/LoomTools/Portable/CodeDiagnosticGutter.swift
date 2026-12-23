import Foundation
import LoomCompiler

public struct LoomCodeDiagnostic: Equatable {
    public let line: Int
    public let column: Int
    public let message: String
    public let isError: Bool

    public init(line: Int, column: Int, message: String, isError: Bool = true) {
        self.line = line
        self.column = column
        self.message = message
        self.isError = isError
    }
}

struct CodeDiagnosticMark: Equatable {
    let line: Int
    let column: Int
    let range: NSRange
    let message: String
    let isError: Bool
    let hasQuickFix: Bool
}

struct CodeDiagnosticGutter: Equatable {
    let marks: [CodeDiagnosticMark]
    let lines: [Int: Bool]
    var errorLine: Int? { marks.first { $0.isError }?.line }

    init(_ diagnostics: [LoomCodeDiagnostic], in text: String) {
        let located = diagnostics.filter { $0.line > 0 }
        let ranges = LoomSyntax.diagnosticRanges(text, locations: located.map { ($0.line, max(1, $0.column)) })
        marks = zip(located, ranges).map { diagnostic, range in
            CodeDiagnosticMark(line: diagnostic.line, column: diagnostic.column, range: range, message: diagnostic.message, isError: diagnostic.isError, hasQuickFix: false)
        }
        lines = Dictionary(located.map { ($0.line, $0.isError) }) { $0 || $1 }
    }
}
