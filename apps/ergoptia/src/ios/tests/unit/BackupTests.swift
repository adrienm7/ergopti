// apps/ergoptia/src/ios/tests/unit/BackupTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class BackupTests: XCTestCase {
	private func usual() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	private func read(_ file: String) throws -> Backup {
		try Backup(Data(file.utf8), usual: usual(), families: Fixtures.families()) { ["ergopti", "bepo"].contains($0) }
	}

	private func write(_ settings: Settings, layouts: [String: Data] = [:]) throws -> Data {
		try Backup.write(settings, config: ConfigFile.written("", settings, Fixtures.families()), layouts: layouts)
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
		  "mine": "mel★ = Je te rappelle.\\\\nMerci\\nadr = 1, rue = Haute\\n"},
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
		XCTAssertEqual(backup.left, ["gapOpen", "plainPaste", "shapeOpen", "standOpen"])
	}

	/// What goes to iOS and back says all it said, down to the settings iOS lacks.
	func testAFileOfAndroidComesBackWhole() throws {
		let backup = try read(BackupTests.android)
		let again = try object(write(backup.settings, layouts: backup.layouts))
		XCTAssertEqual(again["format"] as? Int, 2)
		let config = try XCTUnwrap(again["config"] as? String)
		for line in ["layout = \"bepo\"", "height_flat_fold = 40", "stand_open = \"float\"", "even_fold = false", "c_hot = \"#6cb6ff\"", "whole = true"] {
			XCTAssertTrue(config.contains(line), "\(line) in \(config)")
		}
		let texts = try XCTUnwrap(again["texts"] as? [String: String])
		XCTAssertEqual(Set(texts.keys), ["mine", "long_bepo"], "what a computer keeps in files of its own")
		let (first, second) = (backup.settings.saved, try read(String(decoding: write(backup.settings), as: UTF8.self)).settings.saved)
		XCTAssertEqual(first.values, second.values)
		XCTAssertEqual(first.hotstrings, second.hotstrings)
		XCTAssertEqual(first.held, second.held)
		XCTAssertEqual(first.recent, second.recent)
	}

	/// What version 0.50.0 of Android wrote is read: what iOS has of it, and the names of the rest.
	func testAPublishedBackup() throws {
		let data = try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/backup_0_50_0.json"))
		let backup = try Backup(data, usual: usual(), families: Fixtures.families()) { _ in true }
		XCTAssertGreaterThan(backup.settings.saved.values.count, 80)
		XCTAssertTrue(backup.left.contains("min_word_length"))
		for name in backup.left { XCTAssertFalse(backup.settings.has(name), name) }
	}

	/// The file of a computer brings what the phone knows, and leaves the other settings alone.
	func testASettingsFileChangesWhatItSays() throws {
		var settings = try usual()
		settings["round"] = .number(12)
		settings.hotstrings = [.init(trigger: "a", output: "b")]
		let backup = try Backup(Data("[phone]\nspace = 9\nbad\n\n[llm]\nenabled = true\n".utf8), usual: settings, families: Fixtures.families()) { _ in true }
		XCTAssertEqual(backup.settings.number("round"), 12)
		XCTAssertEqual(backup.settings.number("space"), 9)
		XCTAssertEqual(backup.settings.hotstrings.count, 1)
		XCTAssertEqual(backup.left, ["llm.enabled"])
		XCTAssertEqual(backup.broken, [3])
		XCTAssertNil(backup.config)
	}

	/// A backup holds the file with its comments.
	func testABackupCarriesTheFile() throws {
		let mine = "[phone]\n# My eyes.\ntext = 130\n\n[llm]\nenabled = true\n"
		let data = try Backup.write(usual(), config: mine, layouts: [:])
		let backup = try Backup(data, usual: usual(), families: Fixtures.families()) { _ in true }
		XCTAssertEqual(backup.config, mine)
		XCTAssertEqual(backup.settings.number("text"), 130)
		XCTAssertEqual(try ConfigFile.written(mine, backup.settings, Fixtures.families()), mine)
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
		let backup = try Backup(write(settings, layouts: ["own-a-moi": own]), usual: usual(), families: Fixtures.families()) { _ in false }
		XCTAssertEqual(backup.left, [])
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
		let file = String(decoding: try write(settings), as: UTF8.self)
		XCTAssertFalse(file.contains("image"), file)
		XCTAssertTrue(file.contains("veil = 40"), file)
		let read = try self.read(#"{"format":1,"texts":{"back":"image"},"booleans":{},"numbers":{"veil":40},"layouts":{}}"#).settings
		XCTAssertEqual(read.text("back"), "")
		XCTAssertEqual(read.number("veil"), 40)
	}

	func testABadFileIsRefusedWhole() {
		let empty = #""booleans":{},"numbers":{},"layouts":{}"#
		for file in [
			"", "[]", #"{"format":3,"texts":{},\#(empty)}"#, #"{"format":2,"texts":{},\#(empty)}"#, "hello", #"{"format":1,"texts":{"layout":"gone"},\#(empty)}"#,
			#"{"format":1,"texts":{},"booleans":{},"numbers":{},"layouts":{"../x":{"name":"x","rows":{},"dead":{}}}}"#
		] { XCTAssertThrowsError(try read(file), file) }
		for bytes in [Data([0xFF, 0xFE, 0]), Data("{\"format\": 2, ".utf8)] {
			XCTAssertThrowsError(try Backup(bytes, usual: usual(), families: Fixtures.families()) { _ in true }) { XCTAssertEqual("\($0)", Texts.Backup.refused) }
		}
	}

	/// A file that says a setting twice is believed where it holds the settings file.
	func testTheSettingsFileOfABackupComesFirst() throws {
		let twice = #"{"format":2,"config":"[phone]\nround = 12\ncaps = false\n","booleans":{"caps":true},"numbers":{"round":3},"texts":{},"layouts":{}}"#
		let settings = try read(twice).settings
		XCTAssertEqual(settings.number("round"), 12)
		XCTAssertFalse(settings.flag("caps"))
	}
}
