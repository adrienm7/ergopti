// apps/ergoptia/src/ios/tests/unit/BackupValuesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// Everything a file of settings may hold: each kind of value goes out as it came, and what is damaged changes nothing.
final class BackupValuesTests: XCTestCase {
	private func usual() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	private func read(_ file: String) throws -> Backup {
		try Backup(Data(file.utf8), usual: usual(), families: Fixtures.families()) { $0 == "ergopti" }
	}

	private func write(_ settings: Settings, layouts: [String: Data] = [:]) throws -> Data {
		try Backup.write(settings, config: ConfigFile.written("", settings, Fixtures.families()), layouts: layouts)
	}

	private func file(_ part: String) -> String {
		var parts = ["booleans": "{}", "numbers": "{}", "texts": "{}", "layouts": "{}"]
		let name = part.prefix { $0 != ":" }
		parts[String(name)] = String(part.dropFirst(name.count + 1))
		return "{\"format\": 1, " + parts.map { "\"\($0)\": \($1)" }.joined(separator: ", ") + "}"
	}

	/// A layout is kept as it is, whatever it holds besides its keys.
	func testEveryValueOfALayoutGoesThrough() throws {
		let layout = #"{"name":"Mienne","rows":{"KeyA":["a",null]},"dead":{},"more":{"on":true,"off":false,"half":1.5,"list":[1,"x",null]}}"#
		let backup = try read(file("layouts:{\"own-mienne\":\(layout)}"))
		let kept = try XCTUnwrap(backup.layouts["own-mienne"])
		let written = try write(backup.settings, layouts: ["own-mienne": kept])
		let all = try XCTUnwrap(JSONSerialization.jsonObject(with: written) as? [String: Any])
		let back = try XCTUnwrap((all["layouts"] as? [String: Any])?["own-mienne"] as? NSDictionary)
		XCTAssertEqual(back, try JSONSerialization.jsonObject(with: Data(layout.utf8)) as? NSDictionary)
	}

	func testChangedKeysThatCannotBeReadRefuseTheWholeFile() throws {
		XCTAssertThrowsError(try read(file(#"texts:{"own_ergopti":"{broken"}"#))) {
			XCTAssertEqual("\($0)", "touches changées illisibles : own_ergopti")
		}
		let good = try read(file(#"texts:{"own_ergopti":"{\"KeyA\":[\"é\"]}"}"#))
		XCTAssertEqual(good.settings.ownKeys("ergopti"), ["KeyA": ["é"]])
	}

	/// A row whose file says nothing of its widths has equal ones, as on Android.
	func testARowAloneHasEqualKeys() throws {
		XCTAssertEqual(try read(file(#"texts:{"rowFold":"shift,space"}"#)).settings.text("row"), "even,shift,space")
	}

	/// The widths alone keep the usual keys, and those of a screen no phone has wait for one that has it.
	func testTheWidthsAloneKeepTheKeys() throws {
		let usual = try usual().text("row")
		for (isEven, begins) in [("true", "even,"), ("false", "")] {
			let backup = try read(file("booleans:{\"evenFold\":\(isEven),\"evenHalf\":true}"))
			XCTAssertEqual(backup.settings.text("row"), begins + usual.dropFirst("even,".count), isEven)
			XCTAssertEqual(backup.left, ["evenHalf"])
		}
	}

	/// A switch under the name of changed keys says nothing: it stays apart while a settings file is read, and no backup takes it.
	func testASwitchUnderTheNameOfKeysIsNoKey() throws {
		var settings = try read(file(#"booleans:{"own_ergopti":true,"tipsLater":true}"#)).settings
		XCTAssertEqual(settings.ownKeys("ergopti"), [:])
		try settings.read(ConfigFile("[phone]\nspace = 9\n", settings, Fixtures.families()))
		XCTAssertEqual(settings.saved.foreign, ["own_ergopti": .flag(true)], "the settings file is the truth for what it may hold")
		let written = try XCTUnwrap(JSONSerialization.jsonObject(with: write(settings)) as? [String: Any])
		XCTAssertEqual(written["texts"] as? [String: String], [:])
	}

	/// « beforeFold » is a name of iOS alone: in a file of Android it is another setting, kept for it.
	func testANameThatMeansSomethingElseHereIsKeptApart() throws {
		let backup = try read(file(#"texts:{"beforeFold":"keyboard"}"#))
		XCTAssertEqual(backup.settings.text("beforeFold"), try usual().text("beforeFold"))
		XCTAssertEqual(backup.left, ["beforeFold"])
		let written = try XCTUnwrap(JSONSerialization.jsonObject(with: write(backup.settings)) as? [String: Any])
		let config = try XCTUnwrap(written["config"] as? String)
		XCTAssertTrue(config.contains("before_fold = \"keyboard\""), config)
	}

	/// The same name twice, under two kinds: the switch wins, and nothing stops the reading.
	func testANameUnderTwoKindsIsReadOnce() throws {
		let json = #"{"format":1,"booleans":{"caps":false,"tips":true},"numbers":{"caps":3,"tips":5},"texts":{"caps":"x"},"layouts":{}}"#
		let backup = try read(json)
		XCTAssertFalse(backup.settings.flag("caps"))
		XCTAssertEqual(backup.settings.number("tips"), try usual().number("tips"), "a switch is no number: kept apart")
	}

	/// A line without « = », or with nothing on one side, is no hotstring; the others are read.
	func testOnlyWholeLinesAreHotstrings() throws {
		let backup = try read(file(#"texts:{"mine":"sans signe\n = rien\nvide =\nmel = a = b\\nc\n"}"#))
		XCTAssertEqual(backup.settings.hotstrings, [.init(trigger: "mel", output: "a = b\nc")])
	}

	/// « => » is an abbreviation like another: the first « = » of its line is its own.
	func testAnAbbreviationWithAnEqualSignComesBack() throws {
		var settings = try usual()
		settings.hotstrings = [.init(trigger: "=>", output: "⇒"), .init(trigger: "a=b", output: "un = deux\ntrois"), .init(trigger: "adr", output: "x")]
		let text = String(decoding: try write(settings), as: UTF8.self)
		XCTAssertEqual(try read(text).settings.hotstrings, settings.hotstrings)
		XCTAssertEqual(try read(file(#"texts:{"mine":"adr=12 rue\n= rien\nbon = \nvide"}"#)).settings.hotstrings, [.init(trigger: "adr", output: "12 rue")])
	}

	/// A file written by hand may name a layout twice: the list of layouts must still open.
	func testALayoutUsedLastTwiceIsListedOnce() throws {
		let recent = try read(file(#"texts:{"last":"ergopti,azerty,ergopti"}"#)).settings.recentLayouts
		let items = ["azerty", "bepo", "ergopti"].map { LayoutItem(id: $0, name: $0, language: "fr", source: "") }
		let list = LayoutList(items, scores: try LayoutScores(tsv: ""), recent: recent, language: "fr")
		XCTAssertEqual(list.found("", .all, .recent).map(\.id), ["ergopti", "azerty", "bepo"])
	}
}
