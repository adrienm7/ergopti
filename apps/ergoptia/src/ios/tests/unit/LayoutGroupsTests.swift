// apps/ergoptia/src/ios/tests/unit/LayoutGroupsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The titled groups of the lists of layouts, by the cases both phones replay (layout_groups_vectors.json, which says how
/// each line reads).
final class LayoutGroupsTests: XCTestCase {
	private struct Cases: Decodable {
		struct Case: Decodable {
			let why, current, language: String
			let recent, layouts, groups: [String]
		}

		let cases: [Case]
	}

	private func item(_ line: String) -> LayoutItem {
		let parts = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
		return LayoutItem(id: parts[0], name: parts[0], language: parts[1], source: "")
	}

	private func line(_ group: LayoutList.Group) -> String {
		let kind: String
		switch group.kind {
		case .whole: kind = "whole"
		case .recent: kind = "recent"
		case .mine: kind = "mine"
		case .language(let code): kind = code
		case .others: kind = "others"
		}
		return ([kind] + group.items.map(\.id)).joined(separator: " ")
	}

	func testEachLayoutStandsOnceUnderItsTitle() throws {
		let cases = try JSONDecoder().decode(Cases.self, from: Fixtures.cases("layout_groups_vectors.json")).cases
		XCTAssertGreaterThanOrEqual(cases.count, 9)
		let french = Locale(identifier: "fr_FR")
		for each in cases {
			let groups = LayoutList.groups(each.layouts.map(item), current: each.current, recent: each.recent, language: each.language) {
				french.localizedString(forIdentifier: $0) ?? $0
			}
			XCTAssertEqual(groups.map(line), each.groups, each.why)
		}
	}

	func testASearchAndASortAreOneList() throws {
		let items = ["azerty fr", "bepo fr", "qwerty en"].map(item)
		let list = LayoutList(items, scores: try LayoutScores(tsv: ""), recent: ["qwerty"], language: "fr")
		let all = list.groups(" ", .all, .recent, current: "qwerty")
		XCTAssertEqual(all.map(line), ["recent qwerty", "fr azerty bepo"])
		XCTAssertEqual(Set(all.map(\.id)).count, all.count)
		XCTAssertFalse(all.contains { $0.title.isEmpty })
		XCTAssertEqual(list.groups("", .all, .name, current: "qwerty").map(line), ["whole azerty bepo qwerty"])
		XCTAssertEqual(list.groups("rty", .all, .recent, current: "qwerty").map(line), ["whole qwerty azerty"])
		XCTAssertEqual(list.groups("rty", .all, .recent, current: "qwerty").map(\.title), [""])
		XCTAssertTrue(list.groups("nothing", .all, .recent, current: "qwerty").isEmpty)
		// Two languages that are not that of the phone follow it by their names.
		let more = LayoutList(items + [item("neo de")], scores: try LayoutScores(tsv: ""), recent: [], language: "fr")
			.groups("", .all, .recent, current: "azerty")
		XCTAssertEqual(more.prefix(2).map(line), ["recent azerty", "fr bepo"])
		XCTAssertEqual(Set(more.suffix(2).map(line)), ["de neo", "en qwerty"])
		XCTAssertLessThan(more[2].title, more[3].title)
		let others = LayoutList.Group(kind: .others, items: []), mine = LayoutList.Group(kind: .mine, items: [])
		XCTAssertEqual([others.title, mine.title], [Texts.Layouts.others, Texts.OwnLayouts.mine])
	}
}
