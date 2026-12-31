// apps/ergoptia/src/ios/tests/unit/ConfigFileTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// config.toml: written as the computers and Android write it, and the truth of what the keyboard reads.
final class ConfigFileTests: XCTestCase {
	private struct Cases: Decodable {
		struct Written: Decodable {
			let id, before, after: String
			let settings: [String: SettingsCatalog.Value]
		}

		struct Read: Decodable {
			let id, file: String
			let settings: [String: SettingsCatalog.Value]
			let unknown: [String]
			let broken: [Int]
		}

		struct Reread: Decodable {
			let said: String
			let kept: String?
		}

		struct Line: Decodable {
			let id, before, after: String
			let at: [String]
			let value: Int?
		}

		let written: [Written]
		let read: [Read]
		let values: [Reread]
		let lines: [Line]
	}

	private let stamp = "[_meta]\nschema_version = \(ConfigNames.File.version)\n"

	private func cases() throws -> Cases {
		try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/config_vectors.json")))
	}

	private func usual() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	private func written(_ settings: Settings, _ before: String = "") throws -> String {
		try ConfigFile.written(before, settings, Fixtures.families())
	}

	private func read(_ file: String, _ settings: Settings? = nil) throws -> ConfigFile {
		try ConfigFile(file, settings ?? usual(), Fixtures.families())
	}

	/// The cases Android answers too (config_vectors.json).
	func testBothPhonesWriteTheSameFile() throws {
		for one in try cases().written {
			var settings = try usual()
			XCTAssertEqual(try Backup.take(one.settings, into: &settings), [:], one.id)
			if one.settings["last"] == nil { settings.saved.recent = nil }
			XCTAssertEqual(try written(settings, one.before), one.after.replacingOccurrences(of: "{version}", with: String(ConfigNames.File.version)), one.id)
		}
	}

	/// A value read, then written again; one that cannot be read costs its line.
	func testBothPhonesReadTheSameValues() throws {
		for one in try cases().values {
			let toml = Toml("[t]\nv = " + one.said)
			let read = toml[["t", "v"]]
			XCTAssertEqual(read.map { Toml("").with(["t", "v"], $0).text }, one.kept.map { "[t]\nv = \($0)\n" }, one.said)
			if one.kept == nil { XCTAssertEqual(toml.broken.first, 2, one.said) }
		}
	}

	/// One value put in a file, or taken away.
	func testBothPhonesWriteTheSameLines() throws {
		for one in try cases().lines { XCTAssertEqual(Toml(one.before).with(one.at, one.value.map(Toml.Value.whole)).text, one.after, one.id) }
	}

	func testBothPhonesReadTheSame() throws {
		for one in try cases().read {
			let said = try read(one.file)
			XCTAssertEqual(said.values, one.settings, one.id)
			XCTAssertEqual(said.unknown, one.unknown, one.id)
			XCTAssertEqual(said.broken, one.broken, one.id)
		}
	}

	/// Two settings in one place would overwrite each other.
	func testEverySettingHasItsPlace() throws {
		var places: [[String]: String] = [:]
		let settings = try usual()
		for name in try Backup.names(settings, Fixtures.families()) where ConfigFile.holds(name) {
			let path = ConfigFile.path(name, settings.situations)
			XCTAssertNil(places.updateValue(name, forKey: path), name)
			XCTAssertGreaterThan(path.count, 1, name)
		}
		XCTAssertGreaterThan(places.count, 150)
	}

	/// Every setting changed: the file gives them all back.
	func testEveryChoiceComesBack() throws {
		var settings = try usual()
		for row in try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)).pages.flatMap(\.rows) where settings.has(Settings.name(row, .narrow)) {
			let id = Settings.name(row, .narrow)
			switch settings[id] {
			case .flag(let flag): settings[id] = .flag(!flag)
			case .number(let number): settings[id] = .number(number == row.max ? number - 1 : row.values?.last.flatMap { if case .number(let last) = $0 { last } else { nil } } ?? number + 1)
			case .text: if let other = row.values?.last { settings[id] = other }
			}
		}
		settings.layout = "bepo"
		var again = try usual()
		let file = try read(written(settings))
		XCTAssertEqual(file.unknown, [])
		try again.read(file)
		XCTAssertEqual(again.saved.values, settings.saved.values.filter { !Backup.isLocal($0.key) })
		XCTAssertEqual(again.layout, "bepo")
		XCTAssertEqual(try written(again, written(settings)), try written(settings))
	}

	/// What a person would not want in a file they show, or what is no setting.
	func testPrivateThingsStayOut() throws {
		var settings = try usual()
		settings.hotstrings = [.init(trigger: "adr", output: "1 rue de la Paix")]
		settings.change("KeyA", of: "azerty", to: ["é", nil, nil, nil])
		settings.hold("KeyA", of: "azerty", "é è")
		settings["back"] = .text("image")
		(settings.forgotten, settings.config) = (Date(), "12:34")
		XCTAssertEqual(try written(settings), stamp)
	}

	/// The file is the truth: what it no longer says goes back to its usual value, and what no file holds stays.
	func testAnotherFileTakesThePlace() throws {
		var settings = try usual()
		settings["round"] = .number(12)
		settings.hotstrings = [.init(trigger: "a", output: "b")]
		var choices = Settings.Choices()
		var keyboard = settings
		keyboard.choose(.text("comma"), for: "clipJoin", in: &choices)
		try settings.read(read("[phone]\nspace = 9\n", settings))
		XCTAssertFalse(settings.isChosen("round"))
		XCTAssertEqual(settings.number("space"), 9)
		XCTAssertEqual(settings.hotstrings.count, 1)
		settings.follow(choices)
		XCTAssertEqual(settings.text("clipJoin"), "comma", "what was chosen over the keys stays, for this file says nothing of it")
		try settings.read(read("[phone]\nclip_join = \"blank\"\n", settings))
		settings.follow(choices)
		XCTAssertEqual(settings.text("clipJoin"), "blank", "the file says another one now")
	}

	/// A value of a kind no setting has, or a name that is of another setting here, changes nothing and is told.
	func testAValueOfNoSettingIsTold() throws {
		let file = try read("[phone]\nround = 1.5\nspace = [9]\nbefore_fold = \"keyboard\"\ntext = 130\n")
		XCTAssertEqual(file.values, ["text": .number(130)])
		XCTAssertEqual(file.unknown, ["phone.round", "phone.space", "phone.before_fold"])
	}

	func testOnlyATextHasAUsualText() throws {
		XCTAssertNil(try usual().usualText("round"))
		XCTAssertEqual(try usual().usualText("theme"), try usual().text("theme"))
	}

	/// The widths alone, as Android writes a row of which nothing else was changed.
	func testTheWidthsOfARowAlone() throws {
		var settings = try usual()
		let row = settings.text("row")
		try settings.read(read("[phone]\neven_fold = false\n"))
		XCTAssertEqual("even," + settings.text("row"), row)
		XCTAssertEqual(try written(settings), stamp + "\n[phone]\neven_fold = false\n")
	}
}
