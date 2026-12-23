import Foundation

struct CodeHighlighting {
    struct Pass: Equatable {
        let range: NSRange
        let tokens: [LoomCodeToken]
    }

    private enum PendingJSONEdit {
        case none
        case single(range: NSRange, delta: Int)
        case multiple
    }

    private var pendingJSONEdit: PendingJSONEdit = .none
    private var jsonLinesAreIndependent = true
    private var pendingEdit: NSRange?
    private var highlightedTokens: [LoomCodeToken] = []
    private var highlightedLength = 0

    mutating func edited(_ range: NSRange, delta: Int) {
        pendingEdit = pendingEdit.map { NSUnionRange($0, range) } ?? range
        if case .none = pendingJSONEdit {
            pendingJSONEdit = .single(range: range, delta: delta)
        } else {
            pendingJSONEdit = .multiple
        }
    }

    mutating func full(_ text: String, language: LoomCodeLanguage, libraries: Set<String>) -> Pass {
        pendingJSONEdit = .none
        pendingEdit = nil
        if language == .json { jsonLinesAreIndependent = !text.contains("\\\n") }
        let tokens = CodeClassifier.tokens(text, language: language, libraries: libraries)
        highlightedTokens = language == .loom ? tokens : []
        highlightedLength = text.utf16.count
        return Pass(range: NSRange(location: 0, length: highlightedLength), tokens: tokens)
    }

    mutating func edit(_ text: String, language: LoomCodeLanguage, libraries: Set<String>, lines: inout LineOffsetIndex) -> Pass? {
        switch language {
        case .loom: return loomEdit(text, libraries: libraries, lines: &lines)
        case .json: return jsonEdit(text as NSString, lines: &lines)
        case .plain: return nil
        }
    }

    private mutating func loomEdit(_ text: String, libraries: Set<String>, lines: inout LineOffsetIndex) -> Pass? {
        let length = text.utf16.count
        guard let edited = pendingEdit, !highlightedTokens.isEmpty, NSMaxRange(edited) <= length else { return nil }
        let delta = length - highlightedLength
        lines.rebuild(text)
        let old = highlightedTokens
        let new = CodeClassifier.tokens(text, language: .loom, libraries: libraries)
        var prefix = 0
        while prefix < old.count && prefix < new.count && old[prefix] == new[prefix] && NSMaxRange(new[prefix].range) <= edited.location { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix && suffix < new.count - prefix {
            let a = old[old.count - 1 - suffix], b = new[new.count - 1 - suffix]
            guard a.kind == b.kind, a.range.length == b.range.length, a.range.location + delta == b.range.location,
                  b.range.location >= NSMaxRange(edited) else { break }
            suffix += 1
        }
        var low = min(edited.location, prefix > 0 ? NSMaxRange(new[prefix - 1].range) : 0)
        var high = max(NSMaxRange(edited), suffix > 0 ? new[new.count - suffix].range.location : length)
        if prefix < new.count - suffix {
            low = min(low, new[prefix].range.location)
            high = max(high, NSMaxRange(new[new.count - suffix - 1].range))
        }
        high = min(high, length)
        pendingEdit = nil
        pendingJSONEdit = .none
        highlightedTokens = new
        highlightedLength = length
        let changed = new[prefix..<(new.count - suffix)].compactMap { token -> LoomCodeToken? in
            guard token.range.location >= low, NSMaxRange(token.range) <= high else { return nil }
            return LoomCodeToken(kind: token.kind, range: NSRange(location: token.range.location - low, length: token.range.length))
        }
        return Pass(range: NSRange(location: low, length: max(0, high - low)), tokens: changed)
    }

    private mutating func jsonEdit(_ text: NSString, lines: inout LineOffsetIndex) -> Pass? {
        guard jsonLinesAreIndependent, case let .single(edited, delta) = pendingJSONEdit else { return nil }
        let oldLength = lines.totalLength
        guard text.length == oldLength + delta, edited.location <= oldLength,
              edited.length >= delta, NSMaxRange(edited) <= text.length else { return nil }
        let oldRange = NSRange(location: edited.location, length: edited.length - delta)
        let line = lines.line(forOffset: edited.location)
        let start = lines.offset(forLine: line)
        let end = line < lines.lineCount ? lines.offset(forLine: line + 1) : oldLength
        guard NSMaxRange(oldRange) <= end, line == lines.lineCount || NSMaxRange(oldRange) < end else { return nil }
        let range = NSRange(location: start, length: end + delta - start)
        let changedLine = text.substring(with: range)
        guard !changedLine.contains("\\\n"),
              lines.applyEdit(range: oldRange, replacement: text.substring(with: edited), newLength: text.length) else { return nil }
        pendingJSONEdit = .none
        pendingEdit = nil
        return Pass(range: range, tokens: CodeClassifier.json(changedLine))
    }
}
