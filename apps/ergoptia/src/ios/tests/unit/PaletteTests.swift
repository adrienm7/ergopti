// apps/ergoptia/src/ios/tests/unit/PaletteTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The colors the pages and the keyboard ask for one by one, whatever the user chose.
final class PaletteTests: XCTestCase {
	private func settings(_ change: (inout Settings) -> Void = { _ in }) throws -> Settings {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		return settings
	}

	private func isGray(_ tone: Tone) -> Bool {
		let parts = [tone.red, tone.green, tone.blue]
		return parts.max()! - parts.min()! < 0.0001
	}

	func testAColorIsReadOrRefused() {
		XCTAssertEqual(Tone(hex: "6cb6ff")?.hex, "#6cb6ff")
		for text in ["", "6cb6f", "6cb6ff0", "6cb6fg"] { XCTAssertNil(Tone(hex: text), text) }
	}

	func testTheUsersColorsAreThoseOfTheirSettings() throws {
		let colors = ["cHot": "#ff7a59", "cBack": "#101010", "cKey": "#303030", "cFn": "#404040", "cText": "#ffffff", "cEnter": "#226622"]
		let palette = try Palette(
			settings {
				$0["theme"] = .text("custom")
				for (id, color) in colors { $0[id] = .text(color) }
			}, isDark: true, needsStrongEdge: false)
		XCTAssertEqual([palette.accent, palette.back, palette.key, palette.special, palette.ink].map(\.hex), ["#ff7a59", "#101010", "#303030", "#404040", "#ffffff"])
		XCTAssertEqual(palette.dress(.enter).fill.hex, "#226622")
		let usual = try Palette(settings { $0["theme"] = .text("custom") }, isDark: true, needsStrongEdge: false)
		XCTAssertEqual([usual.accent, usual.back, usual.key], [Palette.usualAccent, Palette.ownBack, Palette.ownKey], "none chosen")
	}

	/// Enter is a shade of the keys: of black or gray ones it is a gray, never red.
	func testEnterStaysGrayOnGrayKeys() {
		for key in ["000000", "303030"] {
			var own = Palette.Own()
			(own.back, own.key) = (Tone(hex: "000000"), Tone(hex: key))
			for shade in Palette.Enter.allCases where shade != .accent {
				XCTAssertTrue(isGray(Palette(.custom, .glow, enter: shade, own: own, isDark: true).dress(.enter).fill), "\(key) \(shade)")
			}
		}
	}

	func testTheOtherKeysGoTowardsTheLettersOrAwayFromThem() {
		func special(_ commands: Int) -> Double { Palette(.dark, .glow, commands: commands, isDark: true).special.luminance }
		let key = Palette(.dark, .glow, isDark: true).key.luminance
		XCTAssertEqual(special(0), key, accuracy: 0.0001)
		XCTAssertLessThan(special(-50), key)
		XCTAssertGreaterThan(special(50), key)
		XCTAssertGreaterThan(special(100), special(50))
	}

	func testTheLineAroundAKey() throws {
		func edge(_ edge: Palette.Edge, _ theme: Palette.Theme = .dark) -> (line: Tone?, palette: Palette) {
			let palette = Palette(theme, .glow, edge: edge, isDark: true)
			return (palette.edge(of: palette.key), palette)
		}
		XCTAssertNil(edge(.none).line)
		let key = edge(.none).palette.key.luminance
		XCTAssertGreaterThan(try XCTUnwrap(edge(.lighter).line).luminance, key)
		XCTAssertLessThan(try XCTUnwrap(edge(.darker).line).luminance, key)
		XCTAssertGreaterThan(try XCTUnwrap(edge(.auto).line).luminance, try XCTUnwrap(edge(.lighter).line).luminance, "on a dark background")
		XCTAssertLessThan(
			try XCTUnwrap(edge(.auto, .light).line).luminance, try XCTUnwrap(edge(.darker, .light).line).luminance, "on a light one")
		for theme in Palette.Theme.allCases {
			let (line, palette) = edge(.strong, theme)
			let stands = try max(XCTUnwrap(line).contrast(with: palette.back), XCTUnwrap(line).contrast(with: palette.key))
			XCTAssertGreaterThanOrEqual(stands, Palette.edgeContrast, "\(theme)")
		}
	}

	/// The setting of iOS for more contrast makes the usual line a strong one, and leaves a chosen one alone.
	func testMoreContrastMakesTheLineStrong() throws {
		func line(_ edge: String, _ needsStrongEdge: Bool) throws -> Tone? {
			let palette = try Palette(settings { $0["edge"] = .text(edge) }, isDark: true, needsStrongEdge: needsStrongEdge)
			return palette.edge(of: palette.key)
		}
		XCTAssertEqual(try line("auto", true), try line("strong", false))
		XCTAssertNotEqual(try line("auto", false), try line("strong", false))
		XCTAssertNil(try line("none", true))
	}

	func testWhatIsWrittenStraightOnTheBackgroundReads() {
		for theme in Palette.Theme.allCases {
			for isDark in [false, true] {
				var own = Palette.Own()
				(own.back, own.key, own.ink) = (Tone(hex: "f0f0f0"), Tone(hex: "202020"), .white)
				let palette = Palette(theme, .floating, own: own, isDark: isDark)
				XCTAssertGreaterThanOrEqual(palette.inkOnBack.contrast(with: palette.back), Palette.textContrast, "\(theme)")
				XCTAssertGreaterThanOrEqual(palette.dimOnBack.contrast(with: palette.back), Palette.edgeContrast, "\(theme)")
			}
		}
	}

	func testTheGlowOfTheStarGoesFromBlueToRed() {
		let palette = Palette(.petrol, .glow, star: .shift, isDark: true)
		let fill = palette.dress(.star).fill
		XCTAssertEqual(palette.glow(turn: 0, risen: 1, on: fill).halo.hex, "#3f9bff")
		XCTAssertEqual(palette.glow(turn: 1, risen: 1, on: fill).halo.hex, "#ff3c50")
		XCTAssertEqual(palette.glow(turn: 0.5, risen: 0, on: fill).ink, palette.dress(.star).ink, "before it comes in, the star is as usual")
		for theme in Palette.Theme.allCases {
			let palette = Palette(theme, .glow, star: .gradient, isDark: false)
			let fill = palette.dress(.star).fill
			let inks = [0, 0.5, 1].map { palette.glow(turn: $0, risen: 1, on: fill).ink } + palette.gradient(on: fill)
			for ink in inks { XCTAssertGreaterThanOrEqual(ink.contrast(with: fill), Palette.signContrast, "\(theme)") }
		}
		XCTAssertEqual(Palette.Star.allCases.filter(\.glows), [.shift, .shiftEdge, .glow])
		XCTAssertEqual(Palette.Star.allCases.filter(\.turns), [.shift, .shiftEdge])
	}

	func testTheKeyOfAnOfferIsToldFromIt() {
		for theme in Palette.Theme.allCases {
			let palette = Palette(theme, .glow, isDark: true)
			let dress = palette.offer(isStar: false, isLight: true)
			XCTAssertNotEqual(palette.line(on: dress), dress.fill, "\(theme)")
			XCTAssertLessThan(palette.under(dress).luminance, dress.fill.luminance, "a shadow is darker")
		}
	}
}
