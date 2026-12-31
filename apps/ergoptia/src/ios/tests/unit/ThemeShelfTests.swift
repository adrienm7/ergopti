// apps/ergoptia/src/ios/tests/unit/ThemeShelfTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class ThemeShelfTests: XCTestCase {
	private struct Cases: Decodable {
		struct Case: Decodable {
			let list, theme, gives: String
			let `in`: Bool
			let most: Int
		}

		let known: [String]
		let cases: [Case]
	}

	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	/// The lists of themes of a person, as Android keeps them.
	func testTheListsOfBothPhones() throws {
		let all = try JSONDecoder().decode(
			Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/theme_list_vectors.json")))
		for one in all.cases {
			let list = one.list.split(separator: ",").map(String.init)
			let given = Settings.with(list, one.theme, isIn: one.in, most: one.most, known: all.known.contains)
			XCTAssertEqual(given.joined(separator: ","), one.gives, "\(one)")
		}
	}

	/// The page begins with the first themes of each group; a chip shows one group whole, a text whatever has it in its name.
	func testTheThemesOfAPage() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		func shelf(_ kind: ThemeShelf.Kind, _ sought: String = "") -> ThemeShelf {
			ThemeShelf(catalog, settings, show: kind, sought: sought, across: 2)
		}
		let first = shelf(.all)
		XCTAssertEqual(first.sections.map(\.name), catalog.themeGroups.map(\.name))
		XCTAssertTrue(first.sections.allSatisfy { $0.themes.count == 2 && ($0.whole ?? 0) > 2 })
		XCTAssertEqual(first.chips.count, catalog.themeGroups.count + 1)
		let sky = shelf(.group("sky"))
		XCTAssertEqual(sky.sections.map(\.id), [.group("sky")])
		XCTAssertNil(sky.sections[0].whole)
		XCTAssertEqual(sky.sections[0].themes.count, catalog.readyThemes.filter { $0.group == "sky" }.count)
		XCTAssertEqual(shelf(.group("sky"), " PLANÈ").sections.flatMap(\.themes).map(\.id), ["planets"])
		XCTAssertTrue(shelf(.all, "zzz").sections.isEmpty)
		XCTAssertTrue(shelf(.liked).sections.isEmpty)
		XCTAssertEqual(shelf(.liked).chips.count, first.chips.count + 1, "a page in use keeps its chip")

		let (planets, paper) = (sky.sections[0].themes.first { $0.id == "planets" }!, settings.ready["paper"]!)
		settings.like(planets, true)
		settings.like(paper, true)
		settings.wear(paper)
		settings.wear(planets)
		XCTAssertEqual(shelf(.liked).sections[0].themes.map(\.id), ["paper", "planets"])
		XCTAssertEqual(shelf(.last).sections[0].themes.map(\.id), ["planets", "paper"])
		XCTAssertEqual(shelf(.all).sections[0].id, .liked)
		XCTAssertEqual(shelf(.all).chips.map(\.id).prefix(3), [.all, .liked, .last])
		let file = try Backup.write(settings, layouts: [:])
		let read = try Backup(file, usual: Settings(catalog), known: { _ in true }).settings
		XCTAssertEqual(read.likedThemes, ["paper", "planets"])
		XCTAssertEqual(read.lastThemes, ["planets", "paper"])
		settings.like(paper, false)
		settings.like(planets, false)
		XCTAssertNil(settings.saved.likedThemes)
		settings.lastThemes = []
		XCTAssertNil(settings.saved.lastThemes)
		settings.like(paper, true)
		settings.wear(paper)
		settings.forgetThemes()
		XCTAssertEqual(settings.likedThemes + settings.lastThemes, [])
	}
}
