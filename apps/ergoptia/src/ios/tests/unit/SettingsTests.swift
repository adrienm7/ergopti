// apps/ergoptia/src/ios/tests/unit/SettingsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The settings in force, and the place they give to the keys.
final class SettingsTests: XCTestCase {
	private func settings(_ change: (inout Settings) -> Void = { _ in }) throws -> Settings {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return settings
	}

	/// The moment the fingers were forgotten stays in the file, for the keyboard to forget them too.
	func testWhenTheTouchesWereForgottenIsKept() throws {
		XCTAssertNil(try settings().forgottenTouches)
		let when = Date(timeIntervalSince1970: 1000)
		let changed = try settings { $0.forgottenTouches = when }
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		XCTAssertEqual(try Settings(catalog, json: changed.encoded()).forgottenTouches, when)
	}

	private func frame(isWhole: Bool = false, _ change: (inout Settings) -> Void) throws -> [Double] {
		let sizes = Sizes(try settings(change), .narrow, isLying: false)
		let keys = sizes.keys(in: 400, isPad: isWhole)
		return [keys.left, 0, keys.left + keys.width, 200 - sizes.below]
	}

	func testAChoiceHasAName() throws {
		let settings = try Fixtures.settings()
		XCTAssertEqual(settings.name(of: "nav", in: "layerKey_Space")?.isEmpty, false)
		XCTAssertNil(settings.name(of: "a value to come", in: "layerKey_Space"))
		XCTAssertNil(settings.name(of: "nav", in: "a setting to come"))
	}

	func testTheSideFollowsTheSpaceUntilItIsChosen() throws {
		var settings = try settings { $0["space"] = .number(10) }
		XCTAssertEqual(settings.number("sideFold"), 10)
		// The shared default is a choice like another: it no longer follows.
		settings["sideFold"] = .number(4)
		XCTAssertEqual(settings.number("sideFold"), 4)
		settings.restore("sideFold")
		XCTAssertEqual(settings.number("sideFold"), 10)
	}

	func testTheKeysKeepTheirMargins() throws {
		// Half the space already lies around each key: with four points, two are left to add.
		XCTAssertEqual(try frame { _ in }, [2, 0, 398, 196])
		XCTAssertEqual(try frame { ($0["sideFold"], $0["belowFold"]) = (.number(42), .number(0)) }, [40, 0, 360, 200])
		XCTAssertEqual(try frame { ($0["sideFold"], $0["space"]) = (.number(0), .number(8)) }, [0, 0, 400, 196], "never outside")
	}

	func testANarrowKeyboardStandsOnTheSideChosen() throws {
		for (hand, left, right) in [(0, 80.0, 320.0), (1, 0, 240), (2, 160, 400)] {
			func narrow(_ settings: inout Settings) {
				(settings["sideFold"], settings["widthFold"], settings["handFold"]) = (.number(0), .number(60), .number(hand))
			}
			let found = try frame(narrow)
			XCTAssertEqual(found[0], left, accuracy: 0.001, "hand \(hand)")
			XCTAssertEqual(found[2], right, accuracy: 0.001, "hand \(hand)")
			XCTAssertEqual(try frame(isWhole: true, narrow)[2], 400, "the digits take the whole width")
		}
	}

	func testTheWordsForgottenStaySoAfterAReset() throws {
		var settings = try settings { $0["heightFold"] = .number(60) }
		let now = Date()
		settings.forgotten = now
		settings.reset()
		XCTAssertEqual(settings.number("heightFold"), 54)
		XCTAssertEqual(settings.forgotten, now)
		let again = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)), json: settings.encoded())
		XCTAssertEqual(try XCTUnwrap(again.forgotten).timeIntervalSince(now), 0, accuracy: 0.001)
	}
}
