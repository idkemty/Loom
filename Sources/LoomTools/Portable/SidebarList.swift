import Foundation
import LoomCore

struct SidebarEntry {
    let title: String
    let subtitle: String
    let section: String

    fileprivate func matches(_ query: String) -> Bool {
        query.isEmpty || [title, subtitle, section].contains { $0.lowercased().contains(query) }
    }
}

struct SidebarList {
    enum Row: Equatable {
        case header(String, Int)
        case item(Int)
    }

    struct FilterChange: Equatable {
        let count: String?
        let changesRows: Bool
    }

    let entries: [SidebarEntry]
    private(set) var rows: [Row] = []
    private(set) var query = ""
    private var shown: [Int]
    private var collapsed: Set<String> = []

    init(_ entries: [SidebarEntry]) {
        self.entries = entries
        shown = Array(entries.indices)
        rebuild()
    }

    var hasNoMatches: Bool { shown.isEmpty && !entries.isEmpty }

    func item(at row: Int) -> Int? {
        guard rows.indices.contains(row), case let .item(index) = rows[row] else { return nil }
        return index
    }

    func row(of index: Int) -> Int? { rows.firstIndex(of: .item(index)) }

    func isCollapsed(_ section: String) -> Bool { query.isEmpty && collapsed.contains(section) }

    func height(ofRow row: Int, selected: Bool) -> CGFloat {
        switch rows[row] {
        case .header: return row == 0 ? 24 : 30
        case let .item(index): return selected && !entries[index].subtitle.isEmpty ? 44 : 32
        }
    }

    mutating func toggleSection(at row: Int) -> Bool {
        guard query.isEmpty, rows.indices.contains(row), case let .header(section, _) = rows[row] else { return false }
        collapsed.formSymmetricDifference([section])
        rebuild()
        return true
    }

    mutating func expandSection(of index: Int) -> Bool {
        guard collapsed.remove(entries[index].section) != nil else { return false }
        rebuild()
        return true
    }

    mutating func filter(_ text: String) -> FilterChange {
        let previous = query.lowercased(), next = text.lowercased()
        query = text
        guard next != previous else { return FilterChange(count: nil, changesRows: false) }
        let matches = entries.indices.filter { entries[$0].matches(next) }
        let startsOrEnds = next.isEmpty != previous.isEmpty
        let count = startsOrEnds || matches.count != shown.count ? (next.isEmpty ? "\(entries.count)" : "\(matches.count)/\(entries.count)") : nil
        guard matches != shown || (startsOrEnds && !collapsed.isEmpty) else { return FilterChange(count: count, changesRows: false) }
        shown = matches
        rebuild()
        return FilterChange(count: count, changesRows: true)
    }

    private mutating func rebuild() {
        let counts = Dictionary(shown.map { (entries[$0].section, 1) }, uniquingKeysWith: +)
        rows = []
        var current: String?
        for index in shown {
            let section = entries[index].section
            if !section.isEmpty && section != current { rows.append(.header(section, counts[section] ?? 0)) }
            current = section
            if !isCollapsed(section) { rows.append(.item(index)) }
        }
    }

    static func icon(for section: String, host: [LoomSectionIcon]) -> String {
        let lower = section.lowercased()
        if let icon = host.first(where: { lower.contains($0.match) }) { return icon.symbol }
        return icons.first { lower.contains($0.match) }?.symbol ?? "doc.text"
    }

    private static let icons = [
        LoomSectionIcon("assistant", symbol: "sparkles"),
        LoomSectionIcon("plugin", symbol: "puzzlepiece.extension"),
        LoomSectionIcon("game", symbol: "gamecontroller"),
        LoomSectionIcon("tool", symbol: "wrench.and.screwdriver"),
        LoomSectionIcon("3d", symbol: "cube"),
        LoomSectionIcon("2d", symbol: "atom"),
        LoomSectionIcon("basic", symbol: "square.grid.2x2"),
    ]
}

struct SidebarItemLook: Equatable {
    enum Ink {
        case selection, dimmedSelection, text, secondary, muted, accent
    }

    static let dimmed: CGFloat = 0.84

    let showsSubtitle: Bool
    let showsInlineDetail: Bool
    let isBold: Bool
    let title: Ink
    let subtitle: Ink
    let inlineDetail: Ink
    let icon: Ink

    init(subtitle text: String, selected: Bool, hovered: Bool) {
        showsSubtitle = selected && !text.isEmpty
        showsInlineDetail = !selected && hovered && !text.isEmpty
        isBold = selected
        title = selected ? .selection : .text
        subtitle = selected ? .dimmedSelection : .secondary
        inlineDetail = selected ? .dimmedSelection : .muted
        icon = selected ? .selection : .accent
    }
}

enum SidebarPill {
    static let radius: CGFloat = 10

    static func rect(in bounds: CGRect) -> CGRect? {
        guard bounds.width > 20, bounds.height > 7 else { return nil }
        return bounds.insetBy(dx: 8, dy: 1.5)
    }
}
