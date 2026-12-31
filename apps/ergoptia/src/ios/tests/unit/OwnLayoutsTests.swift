// apps/ergoptia/src/ios/tests/unit/OwnLayoutsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The layouts of the user and what the page of the Lab says of them: the cases of OwnLayoutsTest.java.
final class OwnLayoutsTests: XCTestCase {
	private struct Page: Decodable {
		struct Added: Decodable {
			struct Written: Decodable {
				let name: String
				let language: String
				let rows: [String: [String?]]
				let dead: [String: [String: String]]
			}

			let layout: Written
			let held: [String: String]
		}

		let adds: [String: Added]
	}

	private let pages = Result { try AppPages(json: Data(Fixtures.text("app_pages.json").utf8)) }

	/// What the page says, read as the application does.
	private func said(_ name: String, _ data: [String: Any]) throws -> AppPages.Message {
		try XCTUnwrap(pages.get().message(pages.get().say(name, data)))
	}

	private func own(_ data: [String: Any]) throws -> OwnLayout { try OwnLayout(said("add", data), least: pages.get().leastKeys) }

	private static func layout(_ name: String, keys: Int = 26) -> [String: Any] {
		let rows = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".prefix(keys).map { ("Key\($0)", [$0.lowercased(), NSNull(), NSNull(), NSNull()] as [Any]) }
		return ["name": name, "language": "fr", "rows": Dictionary(uniqueKeysWithValues: rows), "dead": [String: Any]()]
	}

	private func assertRefused(_ data: [String: Any], _ why: String, line: UInt = #line) {
		XCTAssertThrowsError(try own(data), line: line) { XCTAssertEqual($0.localizedDescription, why, line: line) }
	}

	/// Each layout the page gives is kept, read again and typed as it says.
	func testKeepsWhatThePageGives() throws {
		let file = try Fixtures.cases("layout_page_vectors.json")
		let adds = try XCTUnwrap((JSONSerialization.jsonObject(with: file) as? [String: Any])?["adds"] as? [String: [String: Any]])
		let typed = try JSONDecoder().decode(Page.self, from: file).adds
		XCTAssertGreaterThan(adds.count, 0)
		for (sample, given) in adds {
			let wanted = try XCTUnwrap(typed[sample]), least = try pages.get().leastKeys
			guard wanted.layout.rows.count >= least else {
				// A part of a layout, made to be laid over another: the page says it too, and offers no « Ajouter ».
				assertRefused(given, Texts.OwnLayouts.few.with("least", least))
				continue
			}
			let kept = try own(given)
			XCTAssertEqual(kept.held, wanted.held, sample)
			let layout = try Layout(id: "own-a", json: kept.json)
			XCTAssertEqual(layout.name, wanted.layout.name, sample)
			XCTAssertEqual(layout.language, wanted.layout.language, sample)
			XCTAssertEqual(layout.rows, wanted.layout.rows, sample)
			for (state, table) in wanted.layout.dead {
				for (typed, made) in table { XCTAssertEqual(layout.value(typed, after: state), made, "\(sample) \(state)") }
			}
			// The page that changes it gets it back whole.
			let again = try Layout(id: "own-a", json: JSONSerialization.data(withJSONObject: layout.written))
			XCTAssertEqual(try JSONSerialization.data(withJSONObject: again.written, options: .sortedKeys), try JSONSerialization.data(withJSONObject: layout.written, options: .sortedKeys), sample)
		}
	}

	func testReadsWhatIsAskedOfALayout() throws {
		let new = try own(["layout": OwnLayoutsTests.layout("  Une  "), "held": ["KeyA": "à â"], "id": NSNull(), "use": true])
		XCTAssertEqual(new.name, "Une")
		XCTAssertNil(new.id)
		XCTAssertTrue(new.isUsed)
		let changed = try own(["layout": OwnLayoutsTests.layout("Une"), "held": [:] as [String: String], "id": "own-une", "use": false])
		XCTAssertEqual(changed.id, "own-une")
		XCTAssertFalse(changed.isUsed)
		XCTAssertEqual(try Layout(id: "a", json: OwnLayout.renamed(changed.json, to: " Deux ")).name, "Deux")
		XCTAssertThrowsError(try OwnLayout.renamed(Data("[]".utf8), to: "Deux"))
	}

	func testSaysWhyOneIsRefused() {
		assertRefused(["layout": OwnLayoutsTests.layout(" "), "held": [:] as [String: String]], Texts.OwnLayouts.nameless)
		assertRefused(
			["layout": OwnLayoutsTests.layout("Une", keys: 19), "held": [:] as [String: String]], Texts.OwnLayouts.few.with("least", 20))
		var nameless = OwnLayoutsTests.layout("Une")
		nameless["name"] = nil
		assertRefused(["layout": nameless, "held": [:] as [String: String]], Texts.OwnLayouts.nameless)
		assertRefused(["layout": OwnLayoutsTests.layout("Une")], "add")
		assertRefused(["held": [:] as [String: String]], "add")
		var damaged = OwnLayoutsTests.layout("Une")
		damaged["dead"] = ["acute": 3]
		XCTAssertThrowsError(try own(["layout": damaged, "held": [:] as [String: String]])) { XCTAssertTrue($0 is KeyboardDataError) }
	}

	/// Two layouts are two files, whatever the writing of their names.
	func testEachNameHasItsFile() {
		var files: Set<String> = []
		let names = ["Русская", "العربية", "日本語", "Ελληνικά", "Ma disposition", "Ma-disposition 2", "😀", "--", "Cle\u{301}", "\u{301}", "Ma disposition", "Une – deux"]
		let ids = names.map { name -> String in
			let id = OwnLayout.free(name, isTaken: files.contains)
			files.insert(id)
			return id
		}
		XCTAssertEqual(files.count, names.count)
		for id in ids { XCTAssertNotNil(id.range(of: "^own-[a-z0-9-]*$", options: .regularExpression), id) }
		XCTAssertEqual(ids[4], "own-ma-disposition")
		XCTAssertEqual(ids[5], "own-ma-disposition-2")
		// The hash of Java: "😀".hashCode() is 1772899.
		XCTAssertEqual(ids[6], "own--1b0d63")
		XCTAssertEqual(ids[8], "own-cle")
		XCTAssertEqual(ids[10], "own-ma-disposition-3")
		// A sign that is no letter takes nothing from the name.
		XCTAssertEqual(ids[11], "own-une-deux")
	}

	/// A copy holds the keys and the long presses that were changed, under a name nobody has.
	func testCopiesALayoutWithItsChanges() throws {
		let azerty = try Fixtures.layout("azerty").changed(["KeyB": ["ß", nil, "€", nil]])
		var names: Set<String> = []
		for wanted in ["AZERTY (copie)", "AZERTY (copie 2)", "AZERTY (copie 3)"] {
			let name = OwnLayout.copied("AZERTY", isTaken: names.contains)
			XCTAssertEqual(name, wanted)
			names.insert(name)
		}
		let copy = try OwnLayout(copy: azerty, named: "Deux", from: "azerty", held: ["KeyA": "à"], least: 20)
		let read = try Layout(id: "own-deux", json: copy.json)
		XCTAssertEqual(read.name, "Deux")
		XCTAssertEqual(read.language, azerty.language)
		XCTAssertEqual(read.value("KeyB", .altgr), "€")
		XCTAssertEqual(read.rows, azerty.rows)
		XCTAssertEqual(copy.held, ["KeyA": "à"])
	}

	/// What named a layout goes back to the usual one, and nothing of it is left.
	func testForgetsALayoutEverywhere() throws {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		settings.layout = "azerty"
		settings.layout = "own-une"
		settings.change("KeyB", of: "own-une", to: ["ß", nil, nil, nil])
		settings.hold(["KeyA": "à"], of: "own-une")
		settings.hold(["KeyA": "â"], of: "azerty")
		settings.forget(layout: "own-une")
		XCTAssertEqual(settings.layout, Settings.usualLayout)
		XCTAssertEqual(settings.recentLayouts, [Settings.usualLayout, "azerty"])
		XCTAssertEqual(settings.ownKeys("own-une"), [:])
		XCTAssertEqual(settings.held("own-une"), [:])
		XCTAssertEqual(settings.held("azerty"), ["KeyA": "â"])
		// One that is not in use leaves the layout in use alone.
		settings.layout = "azerty"
		settings.forget(layout: "own-deux")
		XCTAssertEqual(settings.layout, "azerty")
		settings.hold([:], of: "azerty")
		XCTAssertEqual(settings.held("azerty"), [:])
	}

	/// The keyboard types with a layout that is tried while the page says so, and the settings keep the one they have.
	func testTriesALayoutForAMoment() throws {
		let now = Date(timeIntervalSince1970: 1000)
		let own = try OwnLayout(said("try", ["layout": OwnLayoutsTests.layout("Une", keys: 3), "held": ["KeyA": "à"]]), least: 0)
		var trial = Trial(own, number: 2, until: now.addingTimeInterval(60))
		trial = try JSONDecoder().decode(Trial.self, from: JSONEncoder().encode(trial))
		XCTAssertTrue(trial.isOn(at: now))
		XCTAssertFalse(trial.isOn(at: now.addingTimeInterval(60)))
		XCTAssertTrue(trial.lasting(until: now.addingTimeInterval(90)).isOn(at: now.addingTimeInterval(60)))
		let settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		let tried = trial.settings(settings)
		XCTAssertEqual(tried.held(tried.layout), ["KeyA": "à"])
		XCTAssertEqual(try trial.layout(tried.layout)?.name, "Une")
		XCTAssertNil(try trial.layout(settings.layout))
		XCTAssertNotEqual(tried.layout, Trial(own, number: 3, until: now).settings(settings).layout)
		XCTAssertEqual(tried.recentLayouts, settings.recentLayouts)
	}

	func testAChangedKeyIsTheUsersOwn() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		var settings = try Settings(catalog)
		settings.change("KeyB", of: "azerty", to: ["ß", nil, "€", nil])
		settings = try Settings(catalog, json: settings.encoded())
		let azerty = try Fixtures.layout("azerty")
		let layout = azerty.changed(settings.ownKeys("azerty"))
		XCTAssertEqual(layout.value("KeyB", []), "ß")
		XCTAssertEqual(layout.value("KeyB", .altgr), "€")
		XCTAssertEqual(layout.value("KeyN", []), azerty.value("KeyN", []))
		// A level nothing is said of gives nothing.
		XCTAssertEqual(azerty.changed(["KeyB": ["ß"]]).rows["KeyB"], ["ß", nil, nil, nil])
		XCTAssertEqual(settings.ownKeys("ergopti"), [:])
		// As Android writes it in a backup, and back.
		let file = try Backup.write(settings, layouts: [:])
		let texts = try XCTUnwrap((JSONSerialization.jsonObject(with: file) as? [String: Any])?["texts"] as? [String: String])
		XCTAssertEqual(texts["own_azerty"], #"{"KeyB":["ß",null,"€",null]}"#)
		XCTAssertEqual(try Backup(file, usual: Settings(catalog)) { _ in true }.settings.ownKeys("azerty"), settings.ownKeys("azerty"))
		settings.change("KeyB", of: "azerty", to: nil)
		XCTAssertEqual(settings.ownKeys("azerty"), [:])
	}
}
