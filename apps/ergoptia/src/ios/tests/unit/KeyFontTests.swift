// apps/ergoptia/src/ios/tests/unit/KeyFontTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class KeyFontTests: XCTestCase {
	private func fonts() throws -> [KeyFont.Carried] { try KeyFont.catalog(json: Data(Fixtures.text("fonts.json").utf8)) }

	private func settings() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	/// Every choice of the setting is a font: none falls back to that of the phone in silence.
	func testEveryChoiceIsAFont() throws {
		let fonts = try fonts()
		let row = try XCTUnwrap(try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)).pages.flatMap(\.rows).first { $0.id == "font" })
		XCTAssertEqual(row.picker, "fonts")
		var plain = 0
		for (value, name) in row.choices {
			guard case .text(let id) = value else { return XCTFail(name) }
			if KeyFont(id, carried: fonts) == .style(.plain) { plain += 1 }
		}
		XCTAssertEqual(plain, 1)
		for font in fonts {
			XCTAssertEqual(KeyFont(font.id, carried: fonts), .carried(font))
			XCTAssertTrue(FileManager.default.fileExists(atPath: Fixtures.resources.appendingPathComponent("fonts/\(font.id).ttf").path), font.id)
		}
	}

	/// A font of the phone and that of a file are no line of the shared list: the settings keep them all the same.
	func testTheOthersAreKept() throws {
		var settings = try settings()
		XCTAssertEqual(KeyFont(settings.text("font"), carried: []), .style(.plain))
		settings["font"] = .text(KeyFont.id(ofPhone: "Georgia"))
		let again = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)), json: settings.encoded())
		XCTAssertEqual(KeyFont(again.text("font"), carried: []), .phone("Georgia"))
		XCTAssertEqual(KeyFont("file", carried: []), .own)
		XCTAssertEqual(KeyFont("of-a-later-version", carried: []), .style(.plain))
	}
}
