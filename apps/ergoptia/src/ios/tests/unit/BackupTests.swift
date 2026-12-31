// apps/ergoptia/src/ios/tests/unit/BackupTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class BackupTests: XCTestCase {
	private func usual() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	private func read(_ file: String) throws -> Backup {
		try Backup(Data(file.utf8), usual: usual()) { ["ergopti", "bepo"].contains($0) }
	}

	private func object(_ data: Data) throws -> [String: Any] { try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]) }

	/// A file as Android writes it, with settings that iOS has under another name, and some it lacks.
	private static let android = """
		{"format": 1,
		 "booleans": {"digitsFold": false, "whole": true, "words_en": false, "evenFold": false, "family_rolls": true, "vibrate": false,
		  "plainPaste": true, "caps": false},
		 "numbers": {"heightFold": 60, "heightOpen": 44, "cHot": -9652481, "gapOpen": 20, "tips": 5, "height_flatFold": 40},
		 "texts": {"layout": "bepo", "last": "bepo,ergopti", "lastFold": "third", "shapeOpen": "as-narrow", "theme": "custom",
		  "rowFold": "shift,space:3,enter", "edgeFold": "keyboard", "long_bepo": "{\\"KeyA\\":\\"é ...\\"}", "standFold": "right", "standOpen": "float",
		  "mine": "[{\\"flags\\":3,\\"output\\":\\"Je te rappelle.\\\\nMerci\\",\\"trigger\\":\\"mel★\\"},\
		{\\"flags\\":1,\\"output\\":\\"1, rue = Haute\\",\\"trigger\\":\\"adr\\"}]"},
		 "layouts": {}}
		"""

	func testAFileOfAndroidIsRead() throws {
		let backup = try read(BackupTests.android)
		let settings = backup.settings
		XCTAssertEqual(settings.layout, "bepo")
		XCTAssertEqual(settings.recentLayouts, ["bepo", "ergopti"])
		XCTAssertEqual(settings.text("lastFold"), "third", "the last column, not the layouts used last")
		XCTAssertFalse(settings.flag("digitsFold"))
		XCTAssertFalse(settings.flag("split"))
		XCTAssertFalse(settings.flag("word_en"))
		XCTAssertFalse(settings.flag("caps"))
		XCTAssertEqual(settings.number("heightFold"), 60)
		XCTAssertEqual(settings.number("heightOpen"), 44)
		XCTAssertEqual(settings.text("cHot"), "#6cb6ff")
		XCTAssertEqual(settings.text("row"), "shift,space:3,enter")
		XCTAssertEqual(settings.held("bepo"), ["KeyA": "é ..."])
		XCTAssertEqual(settings.text("beforeFold"), "keyboard")
		XCTAssertEqual(settings.text("standFold"), "right")
		XCTAssertEqual(settings.text("standOpen"), "right", "iOS has no floating keyboard of its own: the wide screen follows")
		XCTAssertEqual(
			settings.hotstrings, [.init(trigger: "mel★", output: "Je te rappelle.\nMerci"), .init(trigger: "adr", output: "1, rue = Haute")])
		XCTAssertGreaterThan(backup.left, 0)
	}

	/// What goes to iOS and back is what left, down to the settings iOS lacks.
	func testAFileOfAndroidComesBackWhole() throws {
		let (first, backup) = (try object(Data(BackupTests.android.utf8)), try read(BackupTests.android))
		let again = try object(Backup.write(backup.settings, layouts: backup.layouts))
		for part in ["booleans", "numbers", "texts"] {
			let (a, b) = (try XCTUnwrap(first[part] as? NSDictionary), try XCTUnwrap(again[part] as? NSDictionary))
			XCTAssertEqual(a, b, part)
		}
		XCTAssertEqual(again["format"] as? Int, 1)
	}

	func testTheSettingsOfIOSComeBack() throws {
		var settings = try usual()
		settings["split_gap"] = .number(45)
		settings["cBack"] = .text("#fdf6e3")
		settings["row"] = .text("even,shift,space,enter")
		settings["wrap_dashes"] = .flag(true)
		settings.set(family: "rolls", true)
		settings.hotstrings = [.init(trigger: "a★", output: "b\nc")]
		let own = Data(#"{"name":"À moi","rows":{"KeyA":["a","A"]},"dead":{}}"#.utf8)
		settings.layout = "own-a-moi"
		let backup = try Backup(Backup.write(settings, layouts: ["own-a-moi": own]), usual: usual()) { _ in false }
		XCTAssertEqual(backup.left, 0)
		XCTAssertEqual(backup.settings.saved.values, settings.saved.values)
		XCTAssertEqual(backup.settings.hotstrings, settings.hotstrings)
		XCTAssertEqual(backup.settings.saved.families, settings.saved.families)
		XCTAssertEqual(try Layout(id: "x", json: XCTUnwrap(backup.layouts["own-a-moi"])).name, "À moi")
	}

	/// The picture is not in the file, so neither is the setting that shows it.
	func testThePictureBehindTheKeysStaysOnThePhone() throws {
		var settings = try usual()
		settings["back"] = .text("image")
		settings["veil"] = .number(40)
		let texts = try XCTUnwrap(object(Backup.write(settings, layouts: [:]))["texts"] as? [String: String])
		XCTAssertNil(texts["back"])
		let read = try self.read(#"{"format":1,"texts":{"back":"image"},"booleans":{},"numbers":{"veil":40},"layouts":{}}"#).settings
		XCTAssertEqual(read.text("back"), "")
		XCTAssertEqual(read.number("veil"), 40)
	}

	func testABadFileIsRefusedWhole() {
		let empty = #""booleans":{},"numbers":{},"layouts":{}"#
		for file in [
			"", "[]", #"{"format":2,"texts":{},\#(empty)}"#, #"{"format":1,"texts":{"layout":"gone"},\#(empty)}"#,
			#"{"format":1,"texts":{},"booleans":{},"numbers":{},"layouts":{"../x":{"name":"x","rows":{},"dead":{}}}}"#
		] { XCTAssertThrowsError(try read(file), file) }
	}
}
