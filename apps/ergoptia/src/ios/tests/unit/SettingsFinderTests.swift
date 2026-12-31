// apps/ergoptia/src/ios/tests/unit/SettingsFinderTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class SettingsFinderTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	/// Words of every day, a plural, an accent left out and one slip each find their line, as on Android.
	func testAFewWordsFindTheirLine() throws {
		let finder = try SettingsFinder(catalog())
		for (asked, name) in [
			("vibration", "Vibration"), ("vibrations", "Vibration"), ("vibraiton", "Vibration"), ("duree appui long", "Durée de l’appui long"),
			("hauteur touches", "Hauteur des touches"), ("THEME nuit", "Thème de nuit"), ("mots appris", "Mots appris")
		] {
			XCTAssertEqual(finder.find(asked).first?.name, name, asked)
		}
		XCTAssertTrue(finder.find("sombre").contains { $0.id == "theme" }, "a choice finds its setting")
		XCTAssertTrue(finder.find("monokai").allSatisfy { $0.page == "look" })
		for nothing in ["", " ★ ", "zzzz", "wxyzwxyz"] { XCTAssertTrue(finder.find(nothing).isEmpty, nothing) }
		XCTAssertLessThanOrEqual(finder.find("e").count, SettingsFinder.most)
	}

	/// Every line of a page is found by its own name, and leads to a page that has it.
	func testEverySettingIsFound() throws {
		let catalog = try catalog()
		let finder = SettingsFinder(catalog)
		for page in catalog.pages where page.isHidden != true {
			for row in page.rows {
				XCTAssertFalse(row.label.isEmpty, "\(row.id) has no name")
				let found = finder.find(row.label)
				let best = try XCTUnwrap(found.first { $0.name == row.label }, row.label)
				XCTAssertTrue(catalog.pages.contains { $0.id == best.page && $0.rows.contains { $0.id == best.id } }, row.id)
			}
		}
	}

	func testALineThatIsHiddenLeadsToWhatHidesIt() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		let finder = SettingsFinder(catalog)
		let line = try XCTUnwrap(finder.find("Haut du fond").first)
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
		let line = try XCTUnwrap(finder.find("Silence qui termine une lettre").first)
		XCTAssertEqual(line.id, "morsePause")
		XCTAssertEqual(finder.behind(line, settings)?.id, layouts.id)
		settings.layout = "board-morse-two"
		XCTAssertNil(finder.behind(line, settings))
	}

	/// The search says of each line it shows what hides it: a setting that is nowhere stopped the app, or left it unsaid.
	func testEveryLineFoundSaysWhatHidesIt() throws {
		let catalog = try catalog()
		let one = try Settings(catalog)
		var several = one
		several.take(keyboards: "[{\"id\":\"k1\",\"layout\":\"azerty\",\"languages\":[\"fr\"]}]")
		let layouts = SettingsFinder.Line(id: Settings.layoutName, page: "layouts", title: "Disposition", name: "Disposition utilisée")
		let keyboards = SettingsFinder.Line(id: Settings.keyboardsName, page: "keyboards", title: "Mes claviers", name: "Mes claviers")
		let finder = SettingsFinder(catalog, others: [layouts, keyboards])
		for settings in [one, several] {
			for page in catalog.pages where page.isHidden != true {
				for row in page.rows {
					for line in finder.find(row.label) where line.id == row.id {
						XCTAssertEqual(finder.behind(line, settings) == nil, settings.shows(row), row.id)
					}
				}
			}
		}
	}

	func testWhatStandsOnAPictureLeadsToThePicture() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		let finder = SettingsFinder(catalog)
		let line = try XCTUnwrap(finder.find("Assombrir le fond").first)
		XCTAssertEqual(line.id, "veil")
		XCTAssertEqual(finder.behind(line, settings)?.name, "Image derrière les touches")
		settings["back"] = .text("image")
		XCTAssertNil(finder.behind(line, settings))
	}

	func testLinesOfOtherPagesAreFoundToo() throws {
		let own = SettingsFinder.Line(id: "backup", page: "backup", title: "Sauvegarde", name: "Sauvegarde")
		XCTAssertEqual(try SettingsFinder(catalog(), others: [own]).find("sauvegardes").first?.page, "backup")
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
