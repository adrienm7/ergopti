// apps/ergoptia/src/ios/tests/unit/ThemeTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class ThemeTests: XCTestCase {
	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }
	private func usual() throws -> Settings { try Settings(catalog()) }

	private func palette(_ settings: Settings, isDark: Bool = false) -> Palette {
		Palette(settings, isDark: isDark, needsStrongEdge: false)
	}

	/// Every ready-made theme can be worn, and everything written on it reads well at both ends of its background.
	func testEveryReadyThemeIsReadable() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		XCTAssertFalse(catalog.readyThemes.isEmpty)
		for theme in catalog.readyThemes {
			XCTAssertTrue(catalog.themeGroups.contains { $0.id == theme.group }, theme.id)
			settings.wear(theme)
			XCTAssertEqual(settings.text("theme"), theme.id)
			for style in Palette.Style.allCases {
				settings["style"] = .text(style.rawValue)
				let palette = palette(settings)
				for kind in KeyKind.allCases {
					let dress = palette.dress(kind)
					let least = kind == .character || kind == .text ? Palette.textContrast : Palette.signContrast
					XCTAssertGreaterThanOrEqual(dress.ink.contrast(with: dress.fill), least, "\(theme.id) \(style) \(kind)")
				}
				// The offers of the bar, whose gray end is read as well.
				for dress in [palette.dress(.character), palette.offer(isStar: true, isLight: true), palette.offer(isStar: false, isLight: true)] {
					XCTAssertGreaterThanOrEqual(palette.left(on: dress).contrast(with: dress.fill), Palette.textContrast, "\(theme.id) \(style)")
				}
				for end in [palette.top, palette.back] {
					XCTAssertGreaterThanOrEqual(palette.inkOnBack.contrast(with: end), Palette.textContrast, theme.id)
					XCTAssertGreaterThanOrEqual(palette.dimOnBack.contrast(with: end), Palette.edgeContrast, theme.id)
				}
			}
		}
	}

	/// The letter only reads better on the shade a key swells to.
	func testAKeyThatSwellsKeepsItsLetterReadable() throws {
		var settings = try usual()
		for theme in try catalog().readyThemes {
			settings.wear(theme)
			let palette = palette(settings)
			let dress = palette.dress(.character)
			let end = palette.swelled(dress.fill).tone
			// White has no lighter shade and black no darker one: such a key is flat, as on Android.
			XCTAssertEqual(end == dress.fill, [.white, .black].contains(dress.fill), theme.id)
			XCTAssertGreaterThanOrEqual(dress.ink.contrast(with: end), Palette.textContrast, theme.id)
		}
	}

	/// A gray, or the color of a language, just reads on a whole key: a key one sees through writes all in its ink.
	func testOverAPictureEverythingIsInTheInk() throws {
		var settings = try usual()
		settings.wear(try XCTUnwrap(catalog().readyThemes.first { !$0.scene.isEmpty }))
		let plain = palette(settings)
		XCTAssertFalse(plain.scene.isEmpty)
		let clear = plain.overPicture()
		let language = Language(code: "en")
		let dress = plain.dress(.character)
		XCTAssertNotEqual(plain.dim, plain.ink)
		XCTAssertNotEqual(plain.color(of: language), plain.ink)
		XCTAssertNotEqual(plain.left(on: dress), dress.ink)
		XCTAssertEqual([clear.dim, clear.color(of: language), clear.left(on: dress)], [plain.ink, plain.ink, dress.ink])
		XCTAssertEqual([clear.key, clear.ink, clear.accent], [plain.key, plain.ink, plain.accent])
	}

	func testAReadyThemeComesWithItsOwnAccent() throws {
		let theme = try XCTUnwrap(catalog().readyThemes.first)
		var settings = try usual()
		settings["cHot"] = .text("#ff7a59")
		settings.wear(theme)
		XCTAssertFalse(settings.isChosen("cHot"))
		let own = palette(settings).accent
		settings["cHot"] = .text("#ff7a59")
		XCTAssertNotEqual(palette(settings).accent, own)
		XCTAssertEqual(palette(settings).accent.hex, "#ff7a59")
	}

	func testTheThemeOfTheNightIsWornInTheDarkOnly() throws {
		let theme = try XCTUnwrap(catalog().readyThemes.first)
		var settings = try usual()
		settings["theme"] = .text("green")
		settings["cHot"] = .text("#ff7a59")
		let day = palette(settings)
		XCTAssertEqual(palette(settings, isDark: true).back, day.back, "the same theme until the user chooses one")
		settings["themeNight"] = .text(theme.id)
		XCTAssertEqual(palette(settings).back, day.back)
		let night = palette(settings, isDark: true)
		XCTAssertNotEqual(night.back, day.back)
		XCTAssertNotEqual(night.accent.hex, "#ff7a59", "the accent goes with the theme of the day")
	}

	func testTheUsersBackgroundMayGoFromAColorToAnother() throws {
		var settings = try usual()
		(settings["theme"], settings["cBack"], settings["cTop"]) = (.text("custom"), .text("#101010"), .text("#ffffff"))
		let palette = palette(settings)
		XCTAssertEqual([palette.top.hex, palette.back.hex], ["#ffffff", "#101010"])
		settings.restore("cTop")
		XCTAssertEqual(self.palette(settings).top, self.palette(settings).back)
	}

	// ======= Theme as text =======

	private static let sent = "theme-clavier:1 fond=0c1927 haut=15324d touches=1f4060 accent=6cb6ff"

	func testAThemeGoesAwayAndComesBack() throws {
		var settings = try usual()
		let theme = try XCTUnwrap(catalog().readyThemes.last)
		settings.wear(theme)
		(settings["keyShape"], settings["round"], settings["look"]) = (.text("leaf"), .number(12), .text("swell"))
		let text = ThemeText.write(settings, isDark: false)
		XCTAssertFalse(text.contains("\n"))
		XCTAssertFalse(text.contains("mouvement="), "only what the user chose")
		var other = try usual()
		other["themeNight"] = .text("green")
		try XCTUnwrap(ThemeText("Mon thème : \(text) à bientôt", other)).wear(&other)
		XCTAssertEqual(other.text("theme"), "custom")
		XCTAssertEqual(other.text("themeNight"), "")
		XCTAssertEqual([other.text("keyShape"), other.text("look")], ["leaf", "swell"])
		XCTAssertEqual(other.number("round"), 12)
		let (here, there) = (palette(settings), palette(other))
		XCTAssertEqual([there.back, there.top, there.key, there.ink, there.accent], [here.back, here.top, here.key, here.ink, here.accent])
		XCTAssertEqual(ThemeText.write(other, isDark: false), text)
	}

	func testWhatAThemeDoesNotSayIsDerived() throws {
		var settings = try usual()
		(settings["cText"], settings["cEnter"]) = (.text("#ff0000"), .text("#00ff00"))
		try XCTUnwrap(ThemeText(ThemeTests.sent, settings)).wear(&settings)
		XCTAssertEqual([settings.text("cBack"), settings.text("cTop")], ["#0c1927", "#15324d"])
		XCTAssertEqual([settings.text("cText"), settings.text("cEnter")], ["", ""])
	}

	/// The text comes from anyone: what is no theme changes nothing, and what this version lacks is skipped.
	func testOnlyAWholeThemeIsRead() throws {
		let settings = try usual()
		let bad = [
			"", "bonjour", "theme-clavier:1 ", "theme-clavier:2 fond=0c1927 touches=1f4060 accent=6cb6ff",
			"theme-clavier:1 fond=0c1927 touches=1f4060", "theme-clavier:1 fond=0c1927 touches=1f4060 accent=blue12",
			"theme-clavier:1 fond=0c1927 salut touches=1f4060 accent=6cb6ff",
			ThemeTests.sent + String(repeating: " ", count: 1000)
		]
		for text in bad { XCTAssertNil(ThemeText(text, settings), text) }
		var worn = settings
		try XCTUnwrap(ThemeText(ThemeTests.sent + " forme=étoile arrondi=9999 habit=glow futur=1 layout=azerty", settings)).wear(&worn)
		XCTAssertFalse(worn.isChosen("keyShape"))
		XCTAssertFalse(worn.isChosen("round"))
		XCTAssertEqual(worn.text("style"), "glow")
		XCTAssertEqual(worn.layout, settings.layout)
	}

	// ======= Forms =======

	/// Every outline stays inside its key and comes back where it began.
	func testAnOutlineStaysInItsKey() {
		for outline in KeyOutline.allCases {
			for (width, height, corner) in [(33.0, 44.0, 6.0), (200, 44, 40), (20, 60, 0)] {
				let (start, steps) = outline.steps(width: width, height: height, corner: corner)
				var ends: [SIMD2<Double>] = [start]
				for step in steps {
					switch step {
					case .line(let end): ends.append(end)
					case .curve(let end, let one, let two): ends += [one, two, end]
					}
				}
				for end in ends {
					XCTAssertTrue((-0.001...width + 0.001).contains(end.x) && (-0.001...height + 0.001).contains(end.y), "\(outline) \(end)")
				}
				XCTAssertEqual(ends.last, start, "\(outline)")
			}
		}
	}

	func testALeafAndAnArchAreRoundWhereTheySay() {
		func reaches(_ outline: KeyOutline) -> [Double] {
			let steps = outline.steps(width: 40, height: 40, corner: 6).steps.compactMap { step -> SIMD2<Double>? in
				guard case .line(let end) = step else { return nil }
				return end
			}
			// Where the sides end: top, right, bottom, left.
			return [40 - steps[0].x, 40 - steps[1].y, steps[2].x, steps[3].y].map { ($0 * 10).rounded() / 10 }
		}
		XCTAssertEqual(reaches(.round), [6, 6, 6, 6])
		XCTAssertEqual(reaches(.squircle), [10.8, 10.8, 10.8, 10.8])
		XCTAssertEqual(reaches(.leaf), [3, 16.8, 3, 16.8])
		XCTAssertEqual(reaches(.arch), [16.8, 3, 3, 16.8])
	}

	// ======= Movement =======

	private func key(_ x: Float) -> Key { Key(kind: .character, code: nil, text: nil, x: x, y: 0, width: 1) }

	func testAKeyMovesOnceItsFingerHasLeft() throws {
		let end = 10.01 + KeyMotion.lasts
		var motion = KeyMotion(.pop)
		motion.left(key(1), at: 10, isCalm: false)
		XCTAssertEqual(try XCTUnwrap(motion.look(key(1), at: 10)?.size), 0.88, accuracy: 0.001)
		XCTAssertGreaterThan(try XCTUnwrap(motion.look(key(1), at: 10.1)?.size), 0.88)
		XCTAssertNil(motion.look(key(2), at: 10))
		XCTAssertTrue(motion.moves(10.1))
		XCTAssertNil(motion.look(key(1), at: end))
		XCTAssertTrue(motion.has(key(1)), "its last picture is still to draw")
		motion.rest(end)
		XCTAssertFalse(motion.has(key(1)))
	}

	func testNothingMovesForWhoWantsRest() {
		var calm = KeyMotion(.wave)
		calm.left(key(1), at: 0, isCalm: true)
		XCTAssertFalse(calm.moves(0))
		var none = KeyMotion(.none)
		none.left(key(1), at: 0, isCalm: false)
		XCTAssertFalse(none.moves(0))
	}

	func testFewKeysMoveAtOnce() {
		var motion = KeyMotion(.fade)
		for x in 0..<20 { motion.left(key(Float(x)), at: 0, isCalm: false) }
		XCTAssertEqual((0..<20).filter { motion.has(key(Float($0))) }, Array(12..<20))
	}
}
