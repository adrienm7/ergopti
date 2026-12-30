// apps/ergoptia/src/ios/tests/unit/LookTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class LookTests: XCTestCase {
	/// Every key reads well, whatever the theme, the style and the accent.
	func testEveryKeyIsReadable() {
		let accents = [nil] + ["6cb6ff", "ff7a59", "ffd400", "101010", "ffffff"].map(Tone.init(hex:))
		for theme in Palette.Theme.allCases {
			for style in Palette.Style.allCases {
				for accent in accents {
					for isDark in [false, true] {
						var own = Palette.Own()
						(own.accent, own.back, own.key, own.special, own.ink, own.enter) = (accent, accent, nil, accent, accent, accent)
						let palette = Palette(theme, style, own: own, isDark: isDark)
						for kind in KeyKind.allCases {
							for (place, isActive) in [(0.0, false), (1.0, false), (0.5, true)] {
								let dress = palette.dress(kind, at: place, isActive: isActive)
								let least = kind == .character || kind == .text ? Palette.textContrast : Palette.signContrast
								let contrast = dress.ink.contrast(with: dress.fill)
								XCTAssertGreaterThanOrEqual(contrast, least, "\(theme) \(style) \(kind) \(isActive)")
							}
						}
					}
				}
			}
		}
	}

	func testTheAccentOfThePagesIsReadable() {
		XCTAssertGreaterThanOrEqual(Palette.pageAccent(isDark: false).contrast(with: .white), Palette.textContrast)
		XCTAssertGreaterThanOrEqual(Palette.pageAccent(isDark: true).contrast(with: .black), Palette.textContrast)
	}

	/// Star and Enter have their own colors, which must read as well.
	func testTheStarAndEnterAreReadable() {
		for theme in Palette.Theme.allCases {
			for star in Palette.Star.allCases {
				for enter in Palette.Enter.allCases {
					let palette = Palette(theme, .glow, star: star, enter: enter, isDark: true)
					for kind in [KeyKind.star, .enter] {
						let dress = palette.dress(kind)
						let contrast = dress.ink.contrast(with: dress.fill)
						XCTAssertGreaterThanOrEqual(contrast, Palette.signContrast, "\(theme) \(star) \(enter)")
					}
				}
			}
		}
	}

	private func catalog() throws -> SettingsCatalog { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)) }

	func testSettingsKeepWhatTheUserChose() throws {
		let catalog = try catalog()
		var settings = try Settings(catalog)
		XCTAssertEqual(settings.choice("theme"), Palette.Theme.petrol)
		settings["theme"] = .text("green")
		settings["tips"] = .number(5)
		let rolls = try XCTUnwrap(Fixtures.families().first { $0.id == "rolls" })
		XCTAssertFalse(settings.isOn(rolls))
		settings.set(family: "rolls", true)
		let again = try Settings(catalog, json: settings.encoded())
		XCTAssertEqual(again.choice("theme"), Palette.Theme.green)
		XCTAssertEqual(again.number("tips"), 5)
		XCTAssertTrue(again.isOn(rolls))
	}

	func testAValueThisVersionDoesNotKnowGivesTheDefault() throws {
		let json = Data(#"{"values":{"theme":"gone","tips":99,"old":true},"families":{}}"#.utf8)
		let settings = try Settings(catalog(), json: json)
		XCTAssertEqual(settings.choice("theme"), Palette.Theme.petrol)
		XCTAssertEqual(settings.number("tips"), 3)
	}

	/// The choices offered are those the code has.
	func testEveryChoiceExists() throws {
		func values(_ id: String) throws -> [String] {
			try XCTUnwrap(catalog().pages.flatMap(\.rows).first { $0.id == id }?.values).map { value in
				guard case .text(let text) = value else { throw KeyboardDataError("\(id): a choice that is no text") }
				return text
			}
		}
		XCTAssertEqual(try values("theme"), Palette.Theme.allCases.map(\.rawValue))
		XCTAssertEqual(try values("look"), KeyLook.allCases.map(\.rawValue))
		XCTAssertEqual(try values("keyShape"), KeyOutline.allCases.map(\.rawValue))
		XCTAssertEqual(try values("keyMotion"), KeyMotion.Kind.allCases.map(\.rawValue))
		XCTAssertEqual(try values("style"), Palette.Style.allCases.map(\.rawValue))
		XCTAssertEqual(try values("starStyle"), Palette.Star.allCases.map(\.rawValue))
		XCTAssertEqual(try values("enterColor"), Palette.Enter.allCases.map(\.rawValue))
		XCTAssertEqual(try values("edge"), Palette.Edge.allCases.map(\.rawValue))
		XCTAssertEqual(try values("tipKey"), BarChoices.TipKey.allCases.map(\.rawValue))
		XCTAssertEqual(try values("padSides"), Board.PadSides.allCases.map(\.rawValue))
		XCTAssertEqual(try values("last"), Board.LastColumn.allCases.map(\.rawValue))
		XCTAssertEqual(try values("middle"), Board.MiddleKey.allCases.map(\.rawValue))
		XCTAssertEqual(try Set(values("shape")).subtracting(["iso", "ansi", "compact"]), try boards())
	}

	/// The colors and the rows of keys of the code are those of the data both phones share.
	func testTheCodeHoldsTheSharedColorsAndRows() throws {
		struct Named: Decodable { let id: String }
		struct Shared: Decodable {
			struct Look: Decodable {
				let accent, neutral, gold: String
				let contrast: [String: Double]
				let hues: [[Double]]
				let themes: [Named]
				let sets: [[String: String]]
			}
			struct Shapes: Decodable {
				let rows: [String: [String]]
				let signs: [[String]]
			}
			let look: Look
			let shapes: Shapes
		}
		let shared = try JSONDecoder().decode(
			Shared.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("shared.json")))
		let look = shared.look
		XCTAssertEqual(
			[look.accent, look.neutral, look.gold], [Palette.usualAccent, Palette.neutral, Palette.gold].map(\.hex))
		XCTAssertEqual([look.sets[0]["back"], look.sets[0]["key"]], [Palette.ownBack, Palette.ownKey].map(\.hex))
		XCTAssertEqual(
			look.contrast, ["text": Palette.textContrast, "sign": Palette.signContrast, "edge": Palette.edgeContrast])
		let hues = look.themes.prefix(look.hues.count).map { theme in
			Palette.Theme(rawValue: theme.id).flatMap { Palette.hues[$0] }.map { [$0.keys, $0.accent] }
		}
		XCTAssertEqual(hues, look.hues)
		let rows = ["digits": Board.digits, "upper": Board.upper, "home": Board.home, "lower": Board.lower]
		XCTAssertEqual(shared.shapes.rows, rows)
		XCTAssertEqual(shared.shapes.signs, Board.signRows)
	}

	private func boards() throws -> Set<String> {
		Set(try JSONDecoder().decode([String: [String]].self, from: Data(Fixtures.text("boards.json").utf8)).keys)
	}
}
