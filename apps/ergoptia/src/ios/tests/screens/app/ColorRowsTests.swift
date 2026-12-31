// apps/ergoptia/src/ios/tests/screens/app/ColorRowsTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// The colors of the user's own: how they are written, and what each choice keeps.
@MainActor
final class ColorRowsTests: AppPageTests {
	func testReadsAndWritesAColorAsTheSettingsHoldIt() {
		XCTAssertEqual(Color(hex: "#6cb6ff")?.hex, "#6cb6ff")
		XCTAssertNil(Color(hex: ""))
		XCTAssertNil(Color(hex: "#zzz"))
		XCTAssertEqual(Color(.displayP3, red: 1, green: 0, blue: 0).hex, "#ff0000", "a color sRGB lacks is the nearest one")
	}

	func testChoosesAnAccentByItsName() throws {
		let model = try begin()
		present(model) { AccentGrid(title: "Accent") }
		let accents = model.catalog.accents
		for accent in accents.prefix(3) { XCTAssertTrue(screen.has(accent.name), accent.name) }
		XCTAssertEqual(screen.all.filter(\.isChosen).count, 0)
		try screen.tap(accents[1].name)
		XCTAssertEqual(model.settings.text("cHot"), accents[1].color)
		XCTAssertEqual(screen.all.filter(\.isChosen).map(\.name), [accents[1].name])
	}

	func testTakesASetOfColors() throws {
		let model = try begin()
		present(model) { SetGrid(title: "Palettes") }
		try screen.tap("Palette 2")
		let set = model.catalog.sets[1]
		XCTAssertEqual(["cBack", "cKey", "cHot"].map(model.settings.text), [set.back, set.key, set.accent])
	}

	func testLeavesAColorToTheThemeAgain() throws {
		let model = try begin()
		let row = try XCTUnwrap(model.catalog.row("cBack"))
		present(model) { ColorRow(row: row) }
		XCTAssertFalse(screen.has("Laisser au thème"))
		let well = try XCTUnwrap(screen.views(UIColorWell.self).first)
		let isDark = screen.isDark
		XCTAssertEqual(
			well.selectedColor.map { Color($0).hex }, Color(UIColor(Palette(model.settings, isDark: isDark, needsStrongEdge: false).back)).hex,
			"the color in force is that of the theme")
		well.selectedColor = UIColor(red: 1, green: 0, blue: 0, alpha: 1)
		well.sendActions(for: .valueChanged)
		screen.settle()
		XCTAssertEqual(model.settings.text("cBack"), "#ff0000")
		try screen.tap("Laisser au thème")
		XCTAssertFalse(model.settings.isChosen("cBack"))
	}
}
