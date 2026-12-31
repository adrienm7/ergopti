// apps/ergoptia/src/ios/tests/unit/SizesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class SizesTests: XCTestCase {
	private func settings(_ change: (inout Settings) -> Void = { _ in }) throws -> Settings {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return settings
	}

	func testEachWayToShowTheKeyboardHasItsOwnSizes() throws {
		let settings = try settings { $0["heightOpen"] = .number(40) }
		XCTAssertEqual(Sizes(settings, .narrow, isLying: false).keyHeight, 54)
		XCTAssertEqual(Sizes(settings, .split, isLying: false).keyHeight, 40)
	}

	/// Larger texts asked of iOS make the letters larger, never past the key, and never smaller than they were.
	func testTheLettersFollowTheSizeAskedOfIOS() {
		func letter(_ grown: Double, scale: Double = 1) -> Double { Sizes.letter(height: 50, most: 25, scale: scale, grown: grown) }
		XCTAssertEqual(letter(1), 23)
		XCTAssertEqual(letter(1.2), 27.6, accuracy: 0.001)
		XCTAssertEqual(letter(3), 36)
		XCTAssertEqual(letter(0.8), 23, "smaller texts leave the keys readable")
		XCTAssertEqual(letter(3, scale: 2), 46, "what the user chose here wins")
	}

	/// A size of a screen on its side follows the upright one until it is changed, and counts only once they are apart.
	func testAScreenOnItsSideHasItsOwnSizesWhenAsked() throws {
		var settings = try settings {
			$0["heightFold"] = .number(60)
			$0["text_flat"] = .number(130)
		}
		XCTAssertEqual(Sizes(settings, .narrow, isLying: true).text, 1)
		settings["sizesApart"] = .flag(true)
		XCTAssertEqual(Sizes(settings, .narrow, isLying: true).text, 1.3)
		XCTAssertEqual(Sizes(settings, .narrow, isLying: false).text, 1)
		XCTAssertEqual(Sizes(settings, .narrow, isLying: true).keyHeight, 60)
		settings["height_flatFold"] = .number(38)
		XCTAssertEqual(Sizes(settings, .narrow, isLying: true).keyHeight, 38)
		for id in ["height_flat", "text_flat"] { settings.restore(id, .narrow) }
		XCTAssertEqual(Sizes(settings, .narrow, isLying: true).keyHeight, 60)
		XCTAssertEqual(Sizes(settings, .narrow, isLying: true).text, 1)
		XCTAssertEqual(Sizes(settings, .narrow, isLying: false).keyHeight, 60, "the upright ones stay")
	}

	/// An iPad takes its own sizes first, then those of a screen on its side, then the usual ones.
	func testAnIPadHasItsOwnSizesWhenAsked() throws {
		var settings = try settings {
			$0["heightOpen"] = .number(60)
			$0["height_flatOpen"] = .number(50)
			$0["height_openOpen"] = .number(70)
			$0["apart_openOpen"] = .number(30)
			$0["space_flat"] = .number(8)
		}
		func sizes(_ width: Double, _ height: Double) -> Sizes { Sizes(settings, .split, screen: Screen(width: width, height: height)) }
		XCTAssertEqual(sizes(820, 1180).keyHeight, 60, "nothing is apart until asked")
		settings["openApart"] = .flag(true)
		XCTAssertEqual(sizes(820, 1180).keyHeight, 70)
		XCTAssertEqual(sizes(1180, 820).keyHeight, 70, "held either way")
		XCTAssertEqual(sizes(820, 1180).apart, 26)
		XCTAssertEqual(sizes(844, 390).keyHeight, 60, "a phone on its side is no iPad")
		settings["sizesApart"] = .flag(true)
		XCTAssertEqual(sizes(844, 390).keyHeight, 50)
		XCTAssertEqual(sizes(1180, 820).space, 8, "what the iPad has not chosen")
		XCTAssertEqual(sizes(820, 1180).space, 4)
		settings.restore("height_open", .split)
		XCTAssertEqual(sizes(1180, 820).keyHeight, 50)
		XCTAssertEqual(sizes(820, 1180).keyHeight, 60)
	}

	func testTheMarginsFollowTheSpaceBetweenTheKeys() throws {
		var settings = try settings { $0["space"] = .number(10) }
		XCTAssertEqual(Sizes(settings, .narrow, isLying: false).keys(in: 400, isPad: false).left, 5)
		settings["sideFold"] = .number(4)
		XCTAssertEqual(Sizes(settings, .narrow, isLying: false).keys(in: 400, isPad: false).left, 0)
		settings["sideFold"] = .number(25)
		let keys = Sizes(settings, .narrow, isLying: false).keys(in: 400, isPad: false)
		XCTAssertEqual(keys.left, 20)
		XCTAssertEqual(keys.width, 360)
	}

	func testANarrowerKeyboardStandsWhereAsked() throws {
		var settings = try settings {
			$0["widthFold"] = .number(80)
			$0["sideFold"] = .number(0)
		}
		for (hand, left) in [(0, 40.0), (1, 0), (2, 80)] {
			settings["handFold"] = .number(hand)
			let keys = Sizes(settings, .narrow, isLying: false).keys(in: 400, isPad: false)
			XCTAssertEqual(keys.left, left, accuracy: 0.01)
			XCTAssertEqual(keys.width, 320, accuracy: 0.01)
		}
	}

	func testAKeyboardForOneHandLeavesItsButtonsTheirPlace() throws {
		var settings = try settings()
		XCTAssertEqual(Stand(settings, screen: 390).panel(in: 390).width, 390)
		settings["standFold"] = .text("right")
		var panel = Stand(settings, screen: 390).panel(in: 390)
		XCTAssertEqual(panel.width, 320)
		XCTAssertEqual(panel.left, 70)
		panel = Stand(settings, screen: 320).panel(in: 320)
		XCTAssertEqual(panel.left, Stand.beside, "a small phone keeps the room of the buttons")
		// A wide screen does as the narrow one until it has its own choice.
		XCTAssertEqual(Stand(settings, screen: 820).side, .right)
		XCTAssertEqual(Stand(settings, screen: 820).panel(in: 820).width, 380)
		settings["standOpen"] = .text("full")
		XCTAssertEqual(Stand(settings, screen: 820).side, .full)
		XCTAssertEqual(Stand(settings, screen: 390).side, .right)
	}

	/// What was chosen over the keys holds until the app gives the setting a value again, even the same one.
	func testAChoiceOverTheKeysLastsUntilTheAppChooses() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		var app = try Settings(catalog)
		app.layout = "azerty"
		var choices = Settings.Choices()
		var keys = try Settings(catalog, json: app.encoded())
		keys.choose(.text("bepo"), for: "layout", in: &choices)
		keys.choose(.text("left"), for: "standFold", in: &choices)
		choices = try JSONDecoder().decode(Settings.Choices.self, from: JSONEncoder().encode(choices))
		func opened() throws -> Settings {
			var settings = try Settings(catalog, json: app.encoded())
			settings.follow(choices)
			return settings
		}
		app["tips"] = .number(5)
		XCTAssertEqual(try opened().layout, "bepo")
		XCTAssertEqual(try opened().text("standFold"), "left")
		app.layout = "azerty"
		XCTAssertEqual(try opened().layout, "azerty")
		XCTAssertEqual(try opened().text("standFold"), "left")
		app.reset()
		XCTAssertEqual(try opened().layout, Settings.usualLayout)
		XCTAssertEqual(try opened().text("standFold"), "full")
	}

	func testTheKeyLeftOfTheOneStandsInTheColumn() throws {
		let field = Field()
		let column = SettingsCatalog.Value.text("layout=Backquote,cut,copy,paste")
		let model = try Fixtures.model(field, Fixtures.words()) { $0["beforeFold"] = column }
		let first = model.board.keys.filter { $0.x == 0 && $0.y < 4 }.sorted { $0.y < $1.y }
		XCTAssertEqual(first.map(\.kind), [.character, .cut, .copy, .paste])
		XCTAssertEqual(first.first?.code, "Backquote")
		let bare = try Fixtures.model(field, Fixtures.words()) {
			$0["beforeFold"] = column
			$0["digitsFold"] = .flag(false)
		}
		XCTAssertFalse(bare.board.keys.contains { $0.code == "Backquote" }, "without the digits, a computer key has no place there")
	}
}
