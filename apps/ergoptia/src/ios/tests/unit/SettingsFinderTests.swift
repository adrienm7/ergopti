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
		XCTAssertEqual(finder.find("sombre").first { $0.id == "theme" }?.page, "theme")
		for nothing in ["", " ★ ", "zzzz", "wxyzwxyz"] { XCTAssertTrue(finder.find(nothing).isEmpty, nothing) }
		XCTAssertLessThanOrEqual(finder.find("e").count, SettingsFinder.most)
	}

	/// A line that leads to a setting has its name and its page, and the search finds the setting alone.
	func testALinkLeadsToItsSetting() throws {
		let catalog = try catalog()
		let finder = SettingsFinder(catalog)
		let links = try XCTUnwrap(catalog.pages.first { $0.id == "access" }).rows.filter { $0.type == .link }
		XCTAssertFalse(links.isEmpty)
		for link in links {
			let page = try XCTUnwrap(catalog.pages.first { $0.id == link.page }, link.id)
			let row = try XCTUnwrap(page.rows.first { $0.id == link.to }, link.id)
			XCTAssertEqual(row.label, link.label)
			XCTAssertFalse(link.holdsValue)
			XCTAssertFalse(finder.find(link.label).contains { $0.id == link.id }, link.id)
		}
	}

	/// Every line of a page is found by its own name, and leads to a page that has it.
	func testEverySettingIsFound() throws {
		let catalog = try catalog()
		let finder = SettingsFinder(catalog)
		for page in catalog.pages where page.isHidden != true {
			for row in page.rows where row.type != .link {
				XCTAssertFalse(row.label.isEmpty, "\(row.id) has no name")
				// Its own words find a row iOS lacks, not those that say so.
				let found = finder.find(row.label.replacingOccurrences(of: " — non disponible sur iOS", with: ""))
				let best = try XCTUnwrap(found.first { $0.name == row.label }, row.label)
				// A page that code draws whole has a row of its own name.
				XCTAssertTrue(best.id == best.page || catalog.pages.contains { $0.id == best.page && $0.rows.contains { $0.id == best.id } }, row.id)
			}
		}
	}

	/// What people ask, in their words, is among the first results on both phones.
	func testTheWordsOfTheQuestionsFindTheirSetting() throws {
		struct Question: Decodable { let query: String, typed: [String], expect: [String] }
		struct Asked: Decodable { let fr: [Question] }
		/// How many results stand before one has to slide.
		let seen = 8
		let asked = try JSONDecoder().decode(Asked.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/settings_questions.json")))
		XCTAssertGreaterThan(asked.fr.count, 25)
		let finder = SettingsFinder(try catalog())
		for question in asked.fr {
			for word in question.typed {
				let first = finder.find(word).prefix(seen)
				let isFound = first.contains { line in
					question.expect.contains { line.id.hasPrefix($0) || $0 == "page:\(line.page)" }
				}
				XCTAssertTrue(isFound, "\(question.query) / \(word): \(first.map(\.name))")
			}
		}
	}

	/// Words that no line holds together give the three nearest, never an empty page.
	func testWhatIsNotFoundGivesTheNearest() throws {
		let finder = SettingsFinder(try catalog())
		XCTAssertTrue(finder.find("vibration licorne").isEmpty)
		let near = finder.maybe("vibration licorne")
		XCTAssertEqual(near.count, Tuning.Finder.maybe)
		XCTAssertTrue(near.contains { $0.name.hasPrefix("Vibration") })
		XCTAssertTrue(finder.maybe("zz").isEmpty)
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
		let settings = try Settings(catalog)
		let layouts = SettingsFinder.Line(id: Settings.layoutName, page: "layouts", title: "Disposition", name: "Disposition utilisée")
		let finder = SettingsFinder(catalog, others: [layouts])
		for page in catalog.pages where page.isHidden != true {
			for section in page.sections {
				// The same slot may stand in two sections, each with what hides it.
				for row in section.rows { for line in finder.find(row.label) where line.id == row.id && line.section == section.title {
					XCTAssertEqual(finder.behind(line, settings) == nil, settings.shows(row), row.id) }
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

	/// A result says where its line is: the page and the section, or what the page is for.
	func testAResultSaysWhereItIs() throws {
		let catalog = try catalog()
		let finder = SettingsFinder(catalog, others: [.init(id: "x", page: "backup", title: "Sauvegarde", name: "Licorne")])
		XCTAssertEqual(finder.find("licorne").map(\.place), ["Sauvegarde"])
		let pages = catalog.pages.filter { $0.isHidden != true && $0.reason == nil }
		let page = try XCTUnwrap(pages.first { $0.help != nil })
		XCTAssertEqual(finder.find(page.title).first { $0.id == page.id }?.place, page.help)
		for page in pages {
			// A row may stand in two sections of its page.
			let places = Dictionary(
				grouping: page.sections.flatMap { section in
					section.rows.map { row in
						(row.id, section.title.isEmpty || section.title == row.label ? page.title : "\(page.title) › \(section.title)")
					}
				}, by: \.0)
			for row in page.rows where row.label != page.title {
				guard let line = finder.find(row.label).first(where: { $0.id == row.id && $0.page == page.id }) else { continue }
				XCTAssertTrue(places[row.id]!.contains { $0.1 == line.place }, "\(row.id): \(line.place)")
			}
		}
	}

	/// A page that says nothing more than its name is found by it, and a catalog of one page gives one line.
	func testAPageWithoutWordsIsFoundByItsName() throws {
		let whole = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Fixtures.text("settings.json").utf8)) as? [String: Any])
		var page = try XCTUnwrap((whole["pages"] as? [[String: Any]])?.first { $0["isHidden"] == nil && $0["reason"] == nil })
		(page["help"], page["words"], page["title"]) = (nil, nil, "Licorne")
		page["sections"] = [Any]()
		let finder = try SettingsFinder(SettingsCatalog(json: JSONSerialization.data(withJSONObject: whole.merging(["pages": [page]]) { $1 })))
		XCTAssertEqual(finder.find("licorne").map(\.place), [""])
		XCTAssertEqual(finder.maybe("licorne volante").map(\.name), ["Licorne"])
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
		for page in catalog.pages where page.isHidden != true { XCTAssertTrue(page.reason != nil || page.rows.contains { $0.more != true }, page.id) }
	}

	/// What iOS lacks is said where Android has it: found too, after what can be changed, and it holds nothing.
	func testWhatIOSLacksIsFoundAfterTheRestAndSaysWhy() throws {
		let catalog = try catalog()
		let found = SettingsFinder(catalog).find("vibration")
		let missing = found.map { $0.reason != nil }
		XCTAssertTrue(missing.contains(true) && missing.contains(false))
		XCTAssertEqual(missing, missing.filter { !$0 } + missing.filter { $0 })
		let row = try XCTUnwrap(catalog.row("vibrateKind"))
		XCTAssertEqual(row.type, .missing)
		XCTAssertTrue(row.label.hasSuffix(" — non disponible sur iOS"), row.label)
		XCTAssertFalse(try XCTUnwrap(row.reason).isEmpty)
		XCTAssertFalse(try Settings(catalog).has("vibrateKind"))
		for page in catalog.pages where page.reason != nil { XCTAssertTrue(page.rows.isEmpty && page.title.hasSuffix(" — non disponible sur iOS")) }
	}
}
