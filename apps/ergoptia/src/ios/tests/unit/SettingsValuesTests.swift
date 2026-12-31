// apps/ergoptia/src/ios/tests/unit/SettingsValuesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What a setting accepts, when its row shows, and what the user asked to forget.
final class SettingsValuesTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	private func row(_ id: String) throws -> SettingsCatalog.Row {
		try XCTUnwrap(catalog().pages.flatMap(\.rows).first { $0.id == id }, id)
	}

	private func again(_ settings: Settings) throws -> Settings { try Settings(catalog(), json: settings.encoded()) }

	/// A file may hold anything: only what the row offers gets in.
	func testARowAcceptsItsOwnValuesAlone() throws {
		let settings = try Settings(catalog())
		let cases: [(String, SettingsCatalog.Value, Bool)] = [
			("tool8", .flag(false), true), ("tool8", .number(1), false), ("tool8", .text("true"), false),
			("theme", .text("blue"), true), ("theme", .text("pink"), false), ("theme", .flag(true), false),
			("split_gap", .number(10), true), ("split_gap", .number(60), true), ("split_gap", .number(9), false),
			("split_gap", .number(61), false), ("split_gap", .text("30"), false),
			("cBack", .text(""), true), ("cBack", .text("#6cb6ff"), true), ("cBack", .text("#6CB6FF"), false),
			("cBack", .text("6cb6ff"), false), ("cBack", .text("#6cb6f"), false), ("cBack", .number(1), false),
			("row", .text("space"), true), ("row", .flag(true), false), ("nothing", .flag(true), false)
		]
		for (id, value, isTaken) in cases { XCTAssertEqual(settings.accepts(value, for: id), isTaken, "\(id) \(value)") }
	}

	func testEveryKindOfValueComesBack() throws {
		var settings = try Settings(catalog())
		settings["tool8"] = .flag(false)
		settings["split_gap"] = .number(40)
		settings["theme"] = .text("blue")
		let read = try again(settings)
		XCTAssertFalse(read.flag("tool8"))
		XCTAssertEqual(read.number("split_gap"), 40)
		XCTAssertEqual(read.text("theme"), "blue")
	}

	func testARowShowsWhileItSaysSomething() throws {
		var settings = try Settings(catalog())
		func shown(_ id: String) throws -> Bool { try settings.shows(row(id)) }
		XCTAssertTrue(try shown("theme"), "one without a condition always does")
		XCTAssertFalse(try shown("cBack"), "a color of one's own, with the theme of one's own")
		XCTAssertTrue(try shown("commands"))
		settings["theme"] = .text("custom")
		XCTAssertTrue(try shown("cBack"))
		XCTAssertFalse(try shown("commands"))
	}

	func testTheChoicesHaveTheirNames() throws {
		XCTAssertEqual(try row("padPlace").choices.map(\.value), [.text("center"), .text("left"), .text("right")])
		XCTAssertTrue(try row("padPlace").choices.allSatisfy { !$0.name.isEmpty })
		XCTAssertTrue(try row("tool8").choices.isEmpty)
		XCTAssertEqual(Set(Mode.allCases.map(\.title)).count, 3, "each way to show the keyboard is told from the others")
	}

	func testASetOfColorsLeavesNoneOfTheOnesBefore() throws {
		var settings = try Settings(catalog())
		settings["cText"] = .text("#ff0000")
		settings["cEnter"] = .text("#00ff00")
		let set = try XCTUnwrap(catalog().sets.first)
		settings.take(set)
		XCTAssertEqual(["theme", "cBack", "cKey", "cHot"].map(settings.text), ["custom", set.back, set.key, set.accent])
		XCTAssertEqual(["cFn", "cText", "cEnter"].map(settings.text), ["", "", ""])
	}

	func testTheKeysChangedInALayoutAreItsOwn() throws {
		var settings = try Settings(catalog())
		settings.change("KeyA", of: "ergopti", to: ["x", nil])
		settings.change("KeyA", of: "azerty", to: ["y", nil])
		settings.change("KeyA", of: "ergopti", to: ["z", nil])
		XCTAssertEqual(try again(settings).ownKeys("ergopti"), ["KeyA": ["z", nil]])
		settings.forgetKeys(of: "ergopti")
		XCTAssertEqual(settings.ownKeys("ergopti"), [:])
		XCTAssertEqual(settings.ownKeys("azerty"), ["KeyA": ["y", nil]])
		settings.change("KeyA", of: "azerty", to: nil)
		XCTAssertEqual(settings.ownKeys("azerty"), [:])
	}

	/// The keyboard alone holds what it learned: it forgets what is older than these dates, even after a reset.
	func testWhatIsToForgetIsKeptUntilTheKeyboardDoesIt() throws {
		var settings = try Settings(catalog())
		XCTAssertEqual(settings.hotstrings, [])
		XCTAssertNil(settings.forgottenAddresses)
		XCTAssertNil(settings.forgottenCopies)
		XCTAssertNil(settings.forgottenStatistics)
		XCTAssertNil(settings.forgottenTouches)
		let (first, second) = (Date(timeIntervalSince1970: 1000), Date(timeIntervalSince1970: 2000))
		(settings.forgottenAddresses, settings.forgottenCopies) = (first, second)
		(settings.forgottenStatistics, settings.forgottenTouches) = (first, second)
		settings.reset()
		let read = try again(settings)
		XCTAssertEqual(read.forgottenAddresses, first)
		XCTAssertEqual(read.forgottenCopies, second)
		XCTAssertEqual(read.forgottenStatistics, first)
		XCTAssertEqual(read.forgottenTouches, second)
		settings.replace(by: try Settings(catalog()))
		XCTAssertEqual(settings.forgottenTouches, second, "nor do the choices of a file bring it back")
	}
}
