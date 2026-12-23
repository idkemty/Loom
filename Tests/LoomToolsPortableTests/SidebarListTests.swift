import Foundation
import LoomCore
@testable import LoomTools
import XCTest

final class SidebarListTests: XCTestCase {
    private func list() -> SidebarList {
        SidebarList([
            SidebarEntry(title: "Home", subtitle: "", section: ""),
            SidebarEntry(title: "Alpha", subtitle: "alpha.loom", section: "Pages"),
            SidebarEntry(title: "Beta", subtitle: "", section: "Pages"),
            SidebarEntry(title: "Gamma", subtitle: "", section: "Tools"),
        ])
    }

    func testEverySectionStartsWithItsHeader() {
        let list = list()
        XCTAssertEqual(list.rows, [.item(0), .header("Pages", 2), .item(1), .item(2), .header("Tools", 1), .item(3)])
        XCTAssertEqual(list.row(of: 3), 5)
        XCTAssertEqual(list.item(at: 2), 1)
        for row in [-1, 1, 6] { XCTAssertNil(list.item(at: row)) }
    }

    func testACollapsedSectionKeepsItsHeader() {
        var list = list()
        XCTAssertFalse(list.toggleSection(at: 0))
        XCTAssertFalse(list.toggleSection(at: -1))
        XCTAssertTrue(list.toggleSection(at: 1))
        XCTAssertTrue(list.isCollapsed("Pages"))
        XCTAssertEqual(list.rows, [.item(0), .header("Pages", 2), .header("Tools", 1), .item(3)])
        XCTAssertNil(list.row(of: 1))
        XCTAssertFalse(list.expandSection(of: 3))
        XCTAssertTrue(list.expandSection(of: 2))
        XCTAssertEqual(list.rows, self.list().rows)
    }

    func testAFilterShowsMatchesOfCollapsedSections() {
        var list = list()
        XCTAssertTrue(list.toggleSection(at: 1))
        XCTAssertEqual(list.filter("LOOM"), .init(count: "1/4", changesRows: true))
        XCTAssertEqual(list.rows, [.header("Pages", 1), .item(1)])
        XCTAssertEqual(list.filter("loom"), .init(count: nil, changesRows: false))
        XCTAssertEqual(list.query, "loom")
        XCTAssertEqual(list.filter("alph"), .init(count: nil, changesRows: false))
        XCTAssertEqual(list.filter("none"), .init(count: "0/4", changesRows: true))
        XCTAssertTrue(list.hasNoMatches)
        XCTAssertEqual(list.filter(""), .init(count: "4", changesRows: true))
        XCTAssertEqual(list.rows.count, 4)
        XCTAssertFalse(SidebarList([]).hasNoMatches)
    }

    func testASectionIsOpenWhileAFilterShowsItsItems() {
        var list = list()
        XCTAssertTrue(list.toggleSection(at: 1))
        _ = list.filter("alpha")
        XCTAssertFalse(list.isCollapsed("Pages"))
        XCTAssertFalse(list.toggleSection(at: 0))
        _ = list.filter("")
        XCTAssertTrue(list.isCollapsed("Pages"))
        XCTAssertNil(list.row(of: 1))
    }

    func testAFilterThatMatchesEverythingChangesOnlyTheCount() {
        var list = SidebarList([SidebarEntry(title: "A", subtitle: "", section: "Kit"), SidebarEntry(title: "B", subtitle: "", section: "Kit")])
        XCTAssertEqual(list.filter("kit"), .init(count: "2/2", changesRows: false))
        XCTAssertEqual(list.filter(""), .init(count: "2", changesRows: false))
    }

    func testOnlyASelectedRowWithASubtitleIsTall() {
        let list = list()
        XCTAssertEqual(list.height(ofRow: 1, selected: false), 30)
        XCTAssertEqual(list.height(ofRow: 2, selected: true), 44)
        XCTAssertEqual(list.height(ofRow: 2, selected: false), 32)
        XCTAssertEqual(list.height(ofRow: 3, selected: true), 32)
        XCTAssertEqual(SidebarList([SidebarEntry(title: "A", subtitle: "", section: "Kit")]).height(ofRow: 0, selected: false), 24)
    }

    func testTheDetailMovesUnderTheTitleOfASelectedItem() {
        let selected = SidebarItemLook(subtitle: "a.loom", selected: true, hovered: true)
        XCTAssertTrue(selected.showsSubtitle && selected.isBold)
        XCTAssertFalse(selected.showsInlineDetail)
        XCTAssertEqual([selected.title, selected.subtitle, selected.icon], [.selection, .dimmedSelection, .selection])
        let hovered = SidebarItemLook(subtitle: "a.loom", selected: false, hovered: true)
        XCTAssertTrue(hovered.showsInlineDetail)
        XCTAssertFalse(hovered.showsSubtitle || hovered.isBold)
        XCTAssertEqual([hovered.title, hovered.inlineDetail, hovered.icon], [.text, .muted, .accent])
        let bare = SidebarItemLook(subtitle: "", selected: true, hovered: true)
        XCTAssertFalse(bare.showsSubtitle || bare.showsInlineDetail)
    }

    func testIconsOfTheHostComeFirst() {
        XCTAssertEqual(SidebarList.icon(for: "Developer Tools", host: []), "wrench.and.screwdriver")
        XCTAssertEqual(SidebarList.icon(for: "Developer Tools", host: [LoomSectionIcon("Developer", symbol: "hammer")]), "hammer")
        XCTAssertEqual(SidebarList.icon(for: "3D Games", host: []), "gamecontroller")
        XCTAssertEqual(SidebarList.icon(for: "", host: []), "doc.text")
    }

    func testAPillNeedsRoomForItsCorners() {
        XCTAssertEqual(SidebarPill.rect(in: CGRect(x: 0, y: 0, width: 200, height: 32)), CGRect(x: 8, y: 1.5, width: 184, height: 29))
        XCTAssertNil(SidebarPill.rect(in: CGRect(x: 0, y: 0, width: 20, height: 32)))
        XCTAssertNil(SidebarPill.rect(in: CGRect(x: 0, y: 0, width: 200, height: 7)))
    }
}
