// apps/ergoptia/src/ios/tests/unit/ProfileTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class ProfileTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	/// What the profiles name and iOS does not have: a row of Android's terminal, its plain paste, two of its buttons.
	private static let missing: Set<String> = ["terminalFold", "terminalOpen", "terminalWhole", "plainPaste", "tool1", "tool9"]

	/// Each profile sets what it says, and leaves nothing of the one before.
	func testEachProfileTakesThePlaceOfTheOthers() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		(settings["theme"], settings["round"]) = (.text("dark"), .number(11))
		var left: Set<String> = []
		XCTAssertEqual(catalog.profiles.map(\.id), ["simple", "complete", "large", "developer"])
		for profile in catalog.profiles {
			let fresh = try Settings(catalog).wearing(profile, of: catalog.profiles)
			settings = settings.wearing(profile, of: catalog.profiles)
			for (name, value) in profile.values {
				guard let own = Backup.own(name, value), settings.has(own.id) else {
					left.insert(name)
					XCTAssertEqual(settings.saved.foreign?[name], value, "Android finds it again")
					continue
				}
				XCTAssertEqual(settings[own.id], own.value, "\(profile.id) \(name)")
			}
			XCTAssertEqual(settings.saved.foreign, fresh.saved.foreign)
			XCTAssertEqual(settings.number("round"), 11, "what no profile names stays")
			var worn = settings
			for id in ["theme", "round"] { worn.restore(id) }
			XCTAssertEqual(worn.saved.values, fresh.saved.values, profile.id)
			XCTAssertFalse(try Settings(catalog).changes(to: fresh, catalog).isEmpty)
		}
		XCTAssertEqual(left, ProfileTests.missing)
	}

	func testALargeProfileIsLarge() throws {
		let catalog = try catalog()
		let large = try XCTUnwrap(catalog.profiles.first { $0.id == "large" })
		var before = try Settings(catalog)
		before["text"] = .number(90)
		let after = before.wearing(large, of: catalog.profiles)
		XCTAssertEqual(after.text("row"), "even,shift,star,space:4,back,enter")
		for mode in Mode.allCases { XCTAssertEqual(after.number("height" + mode.rawValue), 72) }
		let changes = before.changes(to: after, catalog)
		XCTAssertTrue(changes.contains("Taille des lettres : 90 % → 120 %"), "\(changes)")
		XCTAssertTrue(changes.contains("Rangée du bas : 1 changement"), "\(changes)")
		XCTAssertTrue(changes.contains { $0.hasPrefix("Hauteur des touches : ") && $0.hasSuffix("→ 72") }, "\(changes)")
	}

	/// Each change is said with the name and the values its page shows.
	func testChangesAreSaidInTheWordsOfThePages() throws {
		let catalog = try catalog()
		let before = try Settings(catalog)
		var after = before
		XCTAssertEqual(before.changes(to: after, catalog), [])
		(after["vibrate"], after["heightFold"], after["correct"]) = (.flag(!before.flag("vibrate")), .number(60), .text("off"))
		after.hotstrings = [.init(trigger: "a", output: "b"), .init(trigger: "c", output: "d")]
		after.layout = "bepo"
		let changes = before.changes(to: after, catalog)
		XCTAssertEqual(changes.count, 5, "\(changes)")
		XCTAssertEqual(changes.first, "Disposition : 1 changement")
		XCTAssertTrue(changes.contains("Vibration : \(before.flag("vibrate") ? "oui → non" : "non → oui")"), "\(changes)")
		XCTAssertTrue(changes.contains("Hauteur des touches : \(before.number("heightFold")) → 60 (écran étroit)"), "\(changes)")
		XCTAssertTrue(changes.contains("Mes hotstrings : 2 changements"), "\(changes)")
	}

	/// Going back takes every choice again, but neither a word asked to be forgotten nor what was chosen over the keys.
	func testGoingBackTakesTheChoicesAgain() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		(settings["text"], settings["pickFilter"]) = (.number(90), .number(2))
		var over = Settings.Choices()
		var keyboard = settings
		keyboard.choose(.number(1), for: "pickFilter", in: &over)
		let before = settings
		settings.reset()
		(settings.forgotten, settings.forgottenStatistics) = (Date(), Date())
		settings.replace(by: before)
		XCTAssertEqual(settings.number("text"), 90)
		XCTAssertNotNil(settings.forgotten)
		XCTAssertNotNil(settings.forgottenStatistics)
		settings.follow(over)
		XCTAssertEqual(settings.number("pickFilter"), 2, "the app gave its values again since")
	}
}
