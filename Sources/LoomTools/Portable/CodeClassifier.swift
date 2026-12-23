import Foundation
import LoomCompiler

public enum LoomCodeLanguage {
    case loom
    case json
    case plain
}

public struct LoomCodeToken: Equatable {
    public enum Kind: String {
        case keyword, view, string, number, comment, symbol, enumCase, binding, interpolation
        case library, member, state, key, literal
    }

    public let kind: Kind
    public let range: NSRange
}

enum CodeClassifier {
    static func tokens(_ text: String, language: LoomCodeLanguage, libraries: Set<String> = []) -> [LoomCodeToken] {
        switch language {
        case .plain: return []
        case .json: return json(text)
        case .loom: return loom(text, libraries: libraries)
        }
    }

    private static func loom(_ text: String, libraries: Set<String>) -> [LoomCodeToken] {
        let ns = text as NSString
        var states = Set<String>()
        if let regex = try? NSRegularExpression(pattern: "\\bstate\\s+([A-Za-z_][A-Za-z0-9_]*)") {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
                states.insert(ns.substring(with: match.range(at: 1)))
            }
        }
        var out: [LoomCodeToken] = []
        for token in LoomSyntax.tokens(text) {
            let kind: LoomCodeToken.Kind
            switch token.kind {
            case .keyword: kind = .keyword
            case .view: kind = .view
            case .string: kind = .string
            case .interpolation: kind = .interpolation
            case .number: kind = .number
            case .comment: kind = .comment
            case .symbol: kind = .symbol
            case .enumCase:
                let end = NSMaxRange(token.range)
                let next = end < ns.length ? ns.character(at: end) : 0
                let beforeDot = token.range.location > 1 ? ns.character(at: token.range.location - 2) : 0
                let chained = (beforeDot >= 48 && beforeDot <= 57) || (beforeDot >= 65 && beforeDot <= 90) || (beforeDot >= 97 && beforeDot <= 122) || beforeDot == 95 || beforeDot == 41 || beforeDot == 34
                kind = next == 40 || chained ? .member : .enumCase
            case .binding: kind = .binding
            case .identifier:
                let name = ns.substring(with: token.range)
                let end = NSMaxRange(token.range)
                let next = end < ns.length ? ns.character(at: end) : 0
                let previous = token.range.location > 0 ? ns.character(at: token.range.location - 1) : 0
                if next == 46, libraries.contains(name) { kind = .library }
                else if previous == 46 { kind = .member }
                else if states.contains(name) { kind = .state }
                else { continue }
            }
            out.append(LoomCodeToken(kind: kind, range: token.range))
        }
        return out
    }

    static func json(_ text: String) -> [LoomCodeToken] {
        let chars = Array(text.utf16)
        var out: [LoomCodeToken] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == 34 {
                var j = i + 1
                while j < chars.count, chars[j] != 34, chars[j] != 10 {
                    j += chars[j] == 92 ? 2 : 1
                }
                let end = j < chars.count && chars[j] == 34 ? j + 1 : min(j, chars.count)
                var k = end
                while k < chars.count, chars[k] == 32 || chars[k] == 9 { k += 1 }
                let isKey = k < chars.count && chars[k] == 58
                out.append(LoomCodeToken(kind: isKey ? .key : .string, range: NSRange(location: i, length: end - i)))
                i = end
            } else if c == 45 || (48...57).contains(c) {
                var j = i + 1
                while j < chars.count, (48...57).contains(chars[j]) || chars[j] == 46 || chars[j] == 101 || chars[j] == 69 || chars[j] == 43 || chars[j] == 45 { j += 1 }
                out.append(LoomCodeToken(kind: .number, range: NSRange(location: i, length: j - i)))
                i = j
            } else if (97...122).contains(c) {
                var j = i
                while j < chars.count, (97...122).contains(chars[j]) { j += 1 }
                let word = String(decoding: chars[i..<j], as: UTF16.self)
                if ["true", "false", "null"].contains(word) { out.append(LoomCodeToken(kind: .literal, range: NSRange(location: i, length: j - i))) }
                i = j
            } else {
                i += 1
            }
        }
        return out
    }
}
