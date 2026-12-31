// apps/ergoptia/src/ios/tests/unit/BarChoicesTests.swift

import XCTest

@testable import KeyboardCore

final class BarChoicesTests: XCTestCase {
	/// A long press on a button names the page of its setting, as Android opens it; what repeats has none.
	func testAButtonKnowsThePageOfItsSetting() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		let page = { (kind: KeyKind) in BarChoices.page(of: kind, in: catalog)?.id }
		XCTAssertEqual([.undo, .clips, .speak, .stand, .layouts, .hide].map(page), ["bar", "clipboard", "voice", "size", "layouts", "bar"])
		XCTAssertNil(page(.back))
	}

	private func choices(_ change: (inout Settings) -> Void = { _ in }) throws -> BarChoices {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return BarChoices(settings)
	}

	func testTheUsualButtonsAreThoseOfAndroid() throws {
		let bar = try choices()
		XCTAssertEqual(bar.buttons(isWide: false, hasEmojis: false, needsGlobe: false), [.emoji, .stand, .clips, .layouts], "the name of the layout ends the bar")
		XCTAssertEqual(bar.buttons(isWide: true, hasEmojis: true, needsGlobe: true), [.stand, .clips, .hands, .globe, .layouts])
		XCTAssertTrue(bar.hasHide)
		XCTAssertFalse(bar.stays)
	}

	func testEachButtonIsChosen() throws {
		let bar = try choices {
			for id in ["tool0", "tool2", "tool3", "barGear", "barStay"] { $0[id] = .flag(true) }
			for id in ["tool8", "tool10", "tool4", "tool12", "barName"] { $0[id] = .flag(false) }
		}
		XCTAssertEqual(bar.buttons(isWide: false, hasEmojis: false, needsGlobe: false), [.undo, .copy, .paste, .settings])
		XCTAssertEqual(bar.ends(needsGlobe: true), [.settings, .globe], "what stays beside the offers")
		XCTAssertFalse(bar.hasHide)
	}

	/// The sign, the line and the text of an offer read on every theme, whatever its look.
	func testTheKeyOfAnOfferReads() {
		for theme in Palette.Theme.allCases {
			for star in Palette.Star.allCases {
				for style in Palette.Style.allCases {
					let palette = Palette(theme, style, star: star, isDark: true)
					for isStar in [false, true] {
						let sign = palette.offer(isStar: isStar, isLight: false)
						XCTAssertGreaterThanOrEqual(sign.ink.contrast(with: sign.fill), Palette.signContrast, "\(theme) \(style) \(star)")
						// The text of the offer stands on this one, and not only a sign.
						let whole = palette.offer(isStar: isStar, isLight: true)
						XCTAssertGreaterThanOrEqual(whole.ink.contrast(with: whole.fill), Palette.textContrast, "\(theme) \(style) \(star)")
					}
				}
			}
		}
	}
}
