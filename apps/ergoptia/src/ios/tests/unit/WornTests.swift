// apps/ergoptia/src/ios/tests/unit/WornTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the widgets know of the settings, and what a touch on one of them changes there.
final class WornTests: XCTestCase {
	private func settings(_ json: Data? = nil) throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)), json: json) }

	private func worn(_ settings: Settings) throws -> Worn {
		Worn(settings, layout: { try? Fixtures.layout($0) }, families: try Fixtures.families(), catalog: try Fixtures.widgets())
	}

	private func used() throws -> Settings {
		var settings = try settings()
		for layout in ["azerty", "bepo", "qwerty", "ergopti", "azerty"] { settings.layout = layout }
		settings["cHot"] = .text("#ff0000")
		settings["stats"] = .flag(false)
		return settings
	}

	/// A touch on a widget must leave the settings as the page of the app would.
	func testATouchChangesTheSettingsAsTheAppDoes() throws {
		for start in [try settings(), try used()] {
			var choices = Settings.Choices()
			var held = start
			held.choose(.text("ergopti"), for: Settings.layoutName, in: &choices)
			for theme in try Fixtures.widgets().themes {
				var changed = start
				changed[Touched.Name.theme] = .text(theme)
				changed.restore(Touched.Name.accent)
				var touched = try settings(XCTUnwrap(Touched.settings(start.encoded(), after: .wear(theme))))
				XCTAssertEqual(touched.text("theme"), theme)
				XCTAssertFalse(touched.isChosen("cHot"))
				touched[Touched.Name.theme] = .text(theme)
				changed[Touched.Name.theme] = .text(theme)
				XCTAssertEqual(touched.saved.values, changed.saved.values)
			}
			var changed = start
			changed.layout = "bepo"
			var touched = try settings(XCTUnwrap(Touched.settings(start.encoded(), after: .type("bepo"))))
			XCTAssertEqual(touched.layout, "bepo")
			XCTAssertEqual(Array(touched.recentLayouts.prefix(3)), Array(changed.recentLayouts.prefix(3)))
			// What was chosen over the keys before the touch ends with it.
			touched.follow(choices)
			XCTAssertEqual(touched.layout, "bepo")
		}
	}

	func testATouchBeforeAnySettingIsWritten() throws {
		XCTAssertEqual(try settings(XCTUnwrap(Touched.settings(nil, after: .wear("rose")))).text("theme"), "rose")
		XCTAssertNil(try Touched.settings(nil, after: .copy("a")))
		// Read as empty, a damaged file would lose the choices of the user.
		for damaged in ["{", "[]", "{}"] { XCTAssertThrowsError(try Touched.settings(Data(damaged.utf8), after: .wear("rose")), damaged) }
	}

	/// The widgets show the choice at once, and find the same when the app or the keyboard writes it again.
	func testTheWidgetsWearWhatWasTouched() throws {
		let start = try used()
		let before = try worn(start)
		XCTAssertEqual(before.layouts.count, 4)
		XCTAssertEqual(before.layout.id, "azerty")
		for link in [WidgetLink.wear("rose"), .wear("light"), .type("bepo")] {
			let settings = try settings(XCTUnwrap(Touched.settings(start.encoded(), after: link)))
			XCTAssertEqual(before.after(link), try worn(settings), "\(link)")
		}
		XCTAssertNil(before.after(.wear("nothing")))
		XCTAssertNil(before.after(.type("nothing")))
		XCTAssertNil(before.after(.open("stats")))
	}

	func testANightOfItsOwnStaysAfterATouch() throws {
		var start = try used()
		start["themeNight"] = .text("violet")
		let after = try XCTUnwrap(worn(start).after(.wear("rose")))
		XCTAssertEqual(after.tones(.theme, isDark: true), try worn(start).tones(.theme, isDark: true))
		XCTAssertNotEqual(after.tones(.theme, isDark: false), try worn(start).tones(.theme, isDark: false))
	}

	func testTheThemesFollowEachOther() throws {
		let themes = try Fixtures.widgets().themes
		var worn = try worn(try settings())
		var seen: [String] = []
		for _ in themes { worn = try XCTUnwrap(worn.after(worn.next)); seen.append(worn.theme) }
		XCTAssertEqual(Set(seen), Set(themes))
	}

	func testItIsSmallAndComesBackAsItWas() throws {
		let worn = try worn(try used())
		let json = try JSONEncoder().encode(worn)
		XCTAssertEqual(try JSONDecoder().decode(Worn.self, from: json), worn)
		// A widget reads it at each drawing.
		XCTAssertLessThan(json.count, 40_000)
	}

	/// The words, the keys and the hotstrings shown are those that write something.
	func testOnlyWhatTheKeyboardDoesIsTaught() throws {
		var settings = try settings()
		let catalog = try Fixtures.widgets()
		let all = try worn(settings)
		XCTAssertFalse(all.layout.words.isEmpty)
		XCTAssertFalse(all.hotstrings.isEmpty)
		XCTAssertTrue(all.layout.letters.isSubset(of: Set(catalog.keyRows.all.joined())))
		for family in try Fixtures.families() { settings.set(family: family.id, false) }
		XCTAssertEqual(try worn(settings).hotstrings, [])
	}

	func testTheFirstChoicesAreThoseOfTheSharedData() throws {
		struct File: Decodable {
			struct Defaults: Decodable, Equatable {
				let metric, streak, layer, emojis, color: String
				let period, goal, transparency: Int
			}

			let defaults: Defaults
		}
		let shared = try JSONDecoder().decode(File.self, from: Data(Fixtures.text("widgets.json").utf8)).defaults
		let own = WidgetChoice("goal")
		XCTAssertEqual(
			shared,
			File.Defaults(
				metric: own.metric.rawValue, streak: own.streak.rawValue, layer: own.layer.rawValue, emojis: own.emojis.rawValue,
				color: own.color.rawValue, period: own.period, goal: own.goal, transparency: own.transparency))
	}
}
