// apps/ergoptia/src/ios/tests/unit/SituationsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// Where the keyboard is, and the value each setting has there: the shared cases, which Android replays too.
final class SituationsTests: XCTestCase {
	private struct Cases: Decodable {
		struct Screen: Decodable {
			let why, `is`: String
			let width, height: Double
			let limit: Int
			let was_wide: Bool
		}
		struct Value: Decodable {
			let why, ask: String
			let stored: [String: SettingsCatalog.Value]
			let `in`: [String]
			let gives: SettingsCatalog.Value?
		}
		struct File: Decodable {
			let name: String
			let path: [String]
		}
		let screens: [Screen]
		let values: [Value]
		let files: [File]
	}

	private func cases() throws -> Cases { try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases").appendingPathComponent("situations_vectors.json"))) }
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	func testEachWindowIsSomewhere() throws {
		let situations = try catalog().situations
		for item in try cases().screens {
			XCTAssertEqual(situations.screen(item.width, item.height, limit: item.limit, wasWide: item.was_wide), item.is, item.why)
		}
	}

	/// iOS gives no installed keyboard the keys of a physical one: the cases of that situation are those of Android.
	func testAnExceptionTakesThePlaceOfTheGeneralValue() throws {
		var seen = 0
		for item in try cases().values where !item.in.contains("physical") {
			var settings = try Settings(catalog())
			for (name, value) in item.stored where settings.has(name) { settings[name] = value }
			_ = settings.move(to: item.in)
			let usual = try Settings(catalog())[item.ask]
			XCTAssertEqual(settings[item.ask], item.gives ?? usual, item.why)
			seen += 1
		}
		XCTAssertGreaterThan(seen, 4)
	}

	func testTheFileHasATableForEach() throws {
		let situations = try catalog().situations
		for item in try cases().files { XCTAssertEqual(ConfigFile.path(item.name, situations), item.path) }
		var settings = try Settings(catalog())
		settings["wide_side@hold"] = .number(250)
		let text = try ConfigFile.written("", settings, [])
		XCTAssertTrue(text.contains("[phone.situations.wide_side]"), text)
		var read = try Settings(catalog())
		try read.read(ConfigFile(text, settings, []))
		XCTAssertEqual(read, settings)
	}

	/// A value that is an exception nowhere is none, and an exception without a value is the general one.
	func testWhatIsNoException() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		XCTAssertNil(catalog.situations.parts("nowhere@hold"))
		XCTAssertFalse(settings.has("nowhere@hold"))
		XCTAssertFalse(settings.has("physical@tipSpace"), "iOS tells its keyboard nothing of a physical one")
		XCTAssertTrue(Backup.isUsual(.flag(false), "physical@tipSpace", settings, []))
		settings["hold"] = .number(400)
		XCTAssertEqual(settings["wide_side@hold"], .number(400))
		let usual = try XCTUnwrap(catalog.row("hold")?.default)
		settings["wide_side@hold"] = usual
		XCTAssertTrue(settings.isChosen("wide_side@hold"), "the usual value is an exception to another general one")
	}

	/// The keyboard takes the values of where it goes, and knows a wide screen from a narrow one.
	func testTheKeyboardMoves() throws {
		let field = Field()
		let model = try Fixtures.model(field, nil) { $0["wide_side@vibrate"] = .flag(!$0.flag("vibrate")) }
		XCTAssertFalse(model.isWideScreen)
		let before = model.settings.flag("vibrate")
		XCTAssertFalse(model.move(to: "narrow_upright"))
		XCTAssertFalse(model.isWideScreen)
		XCTAssertTrue(model.move(to: "wide_side"))
		XCTAssertTrue(model.isWideScreen)
		XCTAssertNotEqual(model.settings.flag("vibrate"), before)
	}

	/// Moving says whether something changed; the exception is listed where it was made, and goes alone.
	func testAMoveChangesWhatIsExcepted() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		XCTAssertFalse(settings.move(to: ["narrow_upright"]))
		settings["wide_side@hold"] = .number(250)
		XCTAssertTrue(settings.move(to: ["wide_side"]))
		XCTAssertFalse(settings.move(to: ["wide_side"]))
		XCTAssertEqual(settings.number("hold"), 250)
		var choices = Settings.Choices()
		settings.choose(.number(300), for: "hold", in: &choices)
		XCTAssertEqual(settings[catalog.situations.key("wide_side", "hold")], .number(300), "a choice goes where the value in force is")
		XCTAssertFalse(settings.isChosen("hold"))
		XCTAssertEqual(settings.exceptions(in: "wide_side", catalog).map(\.row.id), ["hold"])
		XCTAssertTrue(settings.exceptions(in: "wide_upright", catalog).isEmpty)
		let row = try XCTUnwrap(catalog.row("hold"))
		XCTAssertEqual(settings.elsewhere(row).map(\.id), ["wide_side"])
		XCTAssertFalse(settings.isChanged(row), "the general value is still the usual one")
		settings.restore("wide_side@hold")
		XCTAssertNotEqual(settings.number("hold"), 250)
		XCTAssertEqual(catalog.situations.lacks.map(\.id), ["physical"])
		XCTAssertNotNil(catalog.situations.lacks.first?.reason)
	}
}
