// apps/ergoptia/src/ios/tests/unit/ChangesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class ChangesTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	/// Only what the user changed is listed, under its page and in the order of the pages, whatever the mode it was changed in.
	func testTheChangesAreThoseOfTheUser() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		XCTAssertTrue(settings.changes(in: catalog).isEmpty)
		settings["caps"] = .flag(false)
		settings["heightOpen"] = .number(60)
		settings["theme"] = .text("custom")
		let changes = settings.changes(in: catalog)
		XCTAssertEqual(changes.map(\.id), ["theme", "height", "caps"])
		XCTAssertEqual(changes.map(\.page.id), ["theme", "size", "typing"])
	}

	/// A row goes back in every mode, and nothing else moves.
	func testARowGoesBackAlone() throws {
		let catalog = try catalog()
		let first = try Settings(catalog)
		var settings = first
		settings["heightFold"] = .number(60)
		settings["heightOpen"] = .number(61)
		settings["caps"] = .flag(false)
		settings.restore([try XCTUnwrap(catalog.row("height"))])
		XCTAssertEqual(settings.number("heightFold"), first.number("heightFold"))
		XCTAssertEqual(settings.changes(in: catalog).map(\.id), ["caps"])
	}

	/// A page goes back whole, its buttons and what iOS lacks left alone.
	func testAPageGoesBackWhole() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		settings["caps"] = .flag(false)
		settings["vibrate"] = .flag(!settings.flag("vibrate"))
		let page = try XCTUnwrap(catalog.pages.first { $0.id == "feel" })
		settings.restore(page.rows)
		XCTAssertEqual(settings.changes(in: catalog).map(\.id), ["caps"])
	}
}
