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
						let palette = Palette(theme, style, accent: accent, isDark: isDark)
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
		settings.set(family: "rolls", true)
		let again = try Settings(catalog, json: settings.encoded())
		XCTAssertEqual(again.choice("theme"), Palette.Theme.green)
		XCTAssertEqual(again.number("tips"), 5)
		XCTAssertTrue(again.isOn(family: "rolls", usual: false))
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
			try XCTUnwrap(catalog().pages.flatMap(\.rows).first { $0.id == id }?.values)
		}
		XCTAssertEqual(try values("theme"), Palette.Theme.allCases.map(\.rawValue))
		XCTAssertEqual(try values("style"), Palette.Style.allCases.map(\.rawValue))
		XCTAssertEqual(try values("star"), Palette.Star.allCases.map(\.rawValue))
		XCTAssertEqual(try values("enter"), Palette.Enter.allCases.map(\.rawValue))
		XCTAssertEqual(try values("edge"), Palette.Edge.allCases.map(\.rawValue))
		XCTAssertEqual(try values("last_column"), Board.LastColumn.allCases.map(\.rawValue))
		XCTAssertEqual(try values("middle_key"), Board.MiddleKey.allCases.map(\.rawValue))
		XCTAssertEqual(try Set(values("shape")).subtracting(["iso", "ansi", "compact"]), try boards())
	}

	private func boards() throws -> Set<String> {
		Set(try JSONDecoder().decode([String: [String]].self, from: Data(Fixtures.text("boards.json").utf8)).keys)
	}
}
