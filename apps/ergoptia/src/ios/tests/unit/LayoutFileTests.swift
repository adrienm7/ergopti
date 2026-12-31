// apps/ergoptia/src/ios/tests/unit/LayoutFileTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The layouts the user brings, and the keys changed in one: the cases of FilesTest.java.
final class LayoutFileTests: XCTestCase {
	private static func layout(_ name: String, _ first: String = "é") throws -> String {
		let keys = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { ("Key\($0)", [$0 == "A" ? first : $0.lowercased(), nil]) }
		let rows = Dictionary(uniqueKeysWithValues: keys) as [String: [String?]]
		let json = String(decoding: try JSONEncoder().encode(rows), as: UTF8.self)
		return "{\"name\":\(String(decoding: try JSONEncoder().encode(name), as: UTF8.self)),\"rows\":\(json),\"dead\":{}}"
	}

	/// The mark that asks for the drawing of an emoji changes no sign: the library left it out.
	private static func plain(_ value: String?) -> String? { value?.replacingOccurrences(of: "\u{FE0F}", with: "") }

	/// The file of a Mac gives the layout of the library, key by key and level by level.
	func testAFileOfAMacGivesTheLayoutOfTheLibrary() throws {
		for id in ["ergopti", "ergol", "optimot"] {
			let known = try Fixtures.layout(id)
			let read = try LayoutFile.read(Fixtures.keylayout(id))
			let layout = try Layout(id: id, json: read.json)
			var (same, others) = (0, 0)
			for (code, values) in known.rows {
				for (i, value) in values.enumerated() {
					let found = LayoutFileTests.plain(layout.rows[code]?[i])
					// The dead keys of the library have other names.
					let isSame = found == LayoutFileTests.plain(value) || (Layout.deadKey(value) != nil && Layout.deadKey(found) != nil)
					if isSame { same += 1 } else { others += 1 }
				}
			}
			XCTAssertGreaterThan(same, 150, id)
			XCTAssertLessThan(others, 12, "\(id): the library draws some dead keys as a sign")
			let dead = try XCTUnwrap(layout.rows.values.joined().compactMap(Layout.deadKey).first, id)
			XCTAssertFalse(layout.combined(" ", after: dead).isEmpty)
		}
	}

	/// Two layouts are two files, whatever the writing of their names.
	func testEachNameHasItsFile() throws {
		let names = ["Русская", "العربية", "日本語", "Ελληνικά", "Ma disposition", "Ma-disposition 2", "😀", "--", "Cle\u{301}", "\u{301}"]
		let ids = try names.map { try LayoutFile.read(Data(LayoutFileTests.layout($0).utf8)).id }
		XCTAssertEqual(Set(ids).count, names.count)
		for id in ids { XCTAssertNotNil(id.range(of: "^own-[a-z0-9-]*$", options: .regularExpression), id) }
		XCTAssertEqual(ids[4], "own-ma-disposition")
		XCTAssertEqual(ids[8], "own-cle")
		// The hash of Java: "😀".hashCode() is 1772899.
		XCTAssertEqual(ids[6], "own---1b0d63")
	}

	func testADamagedFileIsRefused() throws {
		let own = try LayoutFileTests.layout("Une")
		let select = "<modifierMap id='m' defaultIndex='0'><keyMapSelect mapIndex='0'><modifier keys=''/></keyMapSelect></modifierMap>"
		let deep = String(repeating: "<a>", count: 5000) + String(repeating: "</a>", count: 5000)
		let files = [
			"", "x", "{", "{}", "[]", "null", #"{"name":"a"}"#, #"{"name":"a","rows":[],"dead":{}}"#, #"{"name":"a","rows":{},"dead":{}}"#,
			own.replacingOccurrences(of: #""dead":{}"#, with: #""dead":{"x":3}"#), "<a/>", "<keyboard/>",
			"<keyboard><layouts/></keyboard>", "<keyboard><layouts><layout modifiers='m' mapSet='s'/></layouts></keyboard>",
			"<keyboard><layouts><layout modifiers='m' mapSet='s'/></layouts>\(select)</keyboard>",
			"<keyboard><layouts><layout modifiers='m' mapSet='s'/></layouts><modifierMap id='m'/></keyboard>",
			"<keyboard><keyMapSet id='s'><keyMap index='z'/></keyMapSet></keyboard>", "<keyboard><!-- never closed",
			"<keyboard>\(deep)</keyboard>"
		]
		for file in files {
			let headed = "<?xml version=\"1.1\" encoding=\"UTF-8\"?>\n<!DOCTYPE keyboard SYSTEM \"file://x.dtd\">\n" + file
			for text in [file, headed] {
				XCTAssertThrowsError(try LayoutFile.read(Data(text.utf8)), text) { XCTAssertTrue($0 is KeyboardDataError, "\($0)") }
			}
		}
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
		XCTAssertEqual(settings.ownKeys("ergopti"), [:])
		// As Android writes it in a backup, and back.
		let file = try Backup.write(settings, config: "", layouts: [:])
		let texts = try XCTUnwrap((JSONSerialization.jsonObject(with: file) as? [String: Any])?["texts"] as? [String: String])
		XCTAssertEqual(texts["own_azerty"], #"{"KeyB":["ß",null,"€",null]}"#)
		XCTAssertEqual(try Backup(file, usual: Settings(catalog), families: []) { _ in true }.settings.ownKeys("azerty"), settings.ownKeys("azerty"))
		settings.change("KeyB", of: "azerty", to: nil)
		XCTAssertEqual(settings.ownKeys("azerty"), [:])
	}
}
