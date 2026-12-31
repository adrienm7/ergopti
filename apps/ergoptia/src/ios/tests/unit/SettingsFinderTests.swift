// apps/ergoptia/src/ios/tests/unit/SettingsFinderTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class SettingsFinderTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	private func ready(_ finder: SettingsFinder) throws -> SettingsFinder.Ready {
		try finder.ready(called: Fixtures.text("settings-search.tsv"))
	}

	/// Words of every day, a plural, an accent left out and one slip each find their line, as on Android.
	func testAFewWordsFindTheirLine() throws {
		let finder = try ready(SettingsFinder(catalog()))
		for (asked, name) in [
			("vibration", "Vibration"), ("vibrations", "Vibration"), ("vibraiton", "Vibration"), ("duree appui long", "Durée de l’appui long"),
			("hauteur touches", "Hauteur des touches"), ("THEME nuit", "Thème de nuit"), ("mots appris", "Mots appris")
		] {
			XCTAssertEqual(finder.find(asked).first?.line.name, name, asked)
		}
		XCTAssertTrue(finder.find("sombre").contains { $0.line.id == "theme" }, "a choice finds its setting")
		XCTAssertTrue(finder.find("monokai").filter(\.isSure).allSatisfy { $0.line.page == "look" })
		XCTAssertFalse(finder.find(" ★ ").isEmpty, "a sign people search for")
		for nothing in ["", " … ", "zzzz", "wxyzwxyz"] { XCTAssertTrue(finder.find(nothing).isEmpty, nothing) }
		XCTAssertLessThanOrEqual(finder.find("e").count, SettingsFinder.most)
	}

	/// Every line of a page is found by its own name, and leads to a page that has it.
	func testEverySettingIsFound() throws {
		let catalog = try catalog()
		let finder = try ready(SettingsFinder(catalog))
		for page in catalog.pages where page.isHidden != true {
			for row in page.rows {
				XCTAssertFalse(row.label.isEmpty, "\(row.id) has no name")
				let found = finder.find(row.label)
				let best = try XCTUnwrap(found.first { $0.line.name == row.label }?.line, row.label)
				XCTAssertTrue(catalog.pages.contains { $0.id == best.page && $0.rows.contains { $0.id == best.id } }, row.id)
			}
		}
	}

	func testALineThatIsHiddenLeadsToWhatHidesIt() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		let finder = SettingsFinder(catalog)
		let line = try XCTUnwrap(ready(finder).find("Haut du fond").first?.line)
		XCTAssertEqual(line.id, "cTop")
		XCTAssertEqual(finder.behind(line, settings)?.id, "theme")
		settings["theme"] = .text("custom")
		XCTAssertNil(finder.behind(line, settings))
	}

	/// The layout is no row of the catalog, and settings depend on it: looking for one of them stopped the app.
	func testASettingOfALayoutLeadsToTheLayouts() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		let layouts = SettingsFinder.Line(id: Settings.layoutName, page: "layouts", title: "Disposition", name: "Disposition utilisée")
		let finder = SettingsFinder(catalog, others: [layouts])
		let line = try XCTUnwrap(ready(finder).find("Silence qui termine une lettre").first?.line)
		XCTAssertEqual(line.id, "morsePause")
		XCTAssertEqual(finder.behind(line, settings)?.id, layouts.id)
		settings.layout = "board-morse-two"
		XCTAssertNil(finder.behind(line, settings))
	}

	/// The search says of each line it shows what hides it: a setting that is nowhere stopped the app, or left it unsaid.
	func testEveryLineFoundSaysWhatHidesIt() throws {
		let catalog = try catalog()
		let settings = try Settings(catalog)
		let layouts = SettingsFinder.Line(id: Settings.layoutName, page: "layouts", title: "Disposition", name: "Disposition utilisée")
		let finder = SettingsFinder(catalog, others: [layouts])
		let search = try ready(finder)
		for page in catalog.pages where page.isHidden != true {
			for row in page.rows {
				for line in search.find(row.label).map(\.line) where line.id == row.id {
					XCTAssertEqual(finder.behind(line, settings) == nil, settings.shows(row), row.id)
				}
			}
		}
	}

	func testWhatStandsOnAPictureLeadsToThePicture() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		let finder = SettingsFinder(catalog)
		let line = try XCTUnwrap(ready(finder).find("Assombrir le fond").first?.line)
		XCTAssertEqual(line.id, "veil")
		XCTAssertEqual(finder.behind(line, settings)?.name, "Image derrière les touches")
		settings["back"] = .text("image")
		XCTAssertNil(finder.behind(line, settings))
	}

	func testLinesOfOtherPagesAreFoundToo() throws {
		let own = SettingsFinder.Line(id: "backup", page: "backup", title: "Sauvegarde", name: "Sauvegarde")
		XCTAssertEqual(try ready(SettingsFinder(catalog(), others: [own])).find("sauvegardes").first?.line.page, "backup")
	}

	/// Of the questions written for the settings of the phones, those this search must answer first, and in its first three.
	private static let (first, inThree) = (245, 269)

	/// What people ask finds its setting: the questions Android answers, but for the settings this keyboard lacks.
	func testWhatPeopleAskFindsItsSetting() throws {
		let catalog = try catalog()
		let finder = try ready(SettingsFinder(catalog))
		let names = Set(catalog.pages.filter { $0.isHidden != true }.flatMap(\.rows).map(\.label))
		var (first, inThree, asked) = (0, 0, 0)
		let questions = try String(contentsOf: Fixtures.out.appendingPathComponent("settings-questions.tsv"), encoding: .utf8)
		for row in questions.split(separator: "\n") {
			let columns = row.split(separator: "\t", omittingEmptySubsequences: false)
			let right = columns[1].split(separator: "|").map(String.init).filter(names.contains)
			if right.isEmpty { continue }
			asked += 1
			let place = finder.find(String(columns[0])).prefix(3).firstIndex { right.contains($0.line.name) }
			if place == 0 { first += 1 }
			if place != nil { inThree += 1 }
		}
		// Only the totals: a third of the questions is kept aside, and nobody reads them.
		XCTAssertTrue(first >= Self.first && inThree >= Self.inThree, "\(first) first and \(inThree) in three, of \(asked)")
	}

	/// The part that answers is marked, and what nothing answers is only a guess, said to be one.
	func testAnAnswerSaysHowSureItIs() throws {
		let finder = try ready(SettingsFinder(catalog()))
		let found = try XCTUnwrap(finder.find("vibration").first)
		XCTAssertTrue(found.isSure)
		XCTAssertEqual(found.marks, [0..<9])
		XCTAssertFalse(finder.find("recette de crêpes").contains(where: \.isSure))
	}

	/// The letters around a key are those of the layout in use.
	func testTheKeysAroundALetter() throws {
		let near = try Fixtures.layout("ergopti").near
		XCTAssertFalse(near.isEmpty)
		for (letter, around) in near {
			for other in around { XCTAssertTrue(near[other]?.contains(letter) == true, "\(letter) \(other)") }
		}
	}

	/// A page first shows what most people change, and what the user changed.
	func testAPageKeepsTheRestForLater() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		let row = try XCTUnwrap(catalog.row("commands"))
		XCTAssertTrue(settings.keepsBack(row, .narrow))
		XCTAssertFalse(settings.keepsBack(try XCTUnwrap(catalog.row("theme")), .narrow))
		settings["commands"] = .number(20)
		XCTAssertFalse(settings.keepsBack(row, .narrow))
		settings.restore("commands")
		settings["allSettings"] = .flag(true)
		XCTAssertFalse(settings.keepsBack(row, .narrow))
		for page in catalog.pages where page.isHidden != true { XCTAssertTrue(page.rows.contains { $0.more != true }, page.id) }
	}
}
