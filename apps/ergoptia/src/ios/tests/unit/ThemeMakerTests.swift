// apps/ergoptia/src/ios/tests/unit/ThemeMakerTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class ThemeMakerTests: XCTestCase {
	private struct Cases: Decodable {
		struct Theme: Decodable {
			let color, top, back, key, ink, accent: String
			let deep: Bool
		}
		struct Photo: Decodable {
			let points: [String]
			let color: String
			let deep: Bool
		}

		let themes: [Theme]
		let photos: [Photo]
	}

	private func settings() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	private func hex(_ point: ThemeMaker.Point) -> String { String(format: "#%02x%02x%02x", point.x, point.y, point.z) }

	func testBothPhonesMakeTheSameTheme() throws {
		let all = try JSONDecoder().decode(
			Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/theme_maker_vectors.json")))
		for one in all.themes {
			let made = try XCTUnwrap(ThemeMaker(hex: one.color, isDeep: one.deep))
			XCTAssertEqual(
				[made.top, made.back, made.key, made.ink, made.accent].map(hex), [one.top, one.back, one.key, one.ink, one.accent], one.color)
		}
		for one in all.photos {
			let points = try one.points.map { try XCTUnwrap(ThemeMaker.point($0)) }
			XCTAssertEqual(hex(ThemeMaker.main(points)), one.color, "\(one.points)")
			XCTAssertEqual(ThemeMaker.isDeep(ThemeMaker.mean(points)), one.deep, "\(one.points)")
			let pixels = points.flatMap { point in [point.x, point.y, point.z, 0].map(UInt8.init) }
			XCTAssertEqual(ThemeMaker(pixels: pixels), try XCTUnwrap(ThemeMaker(hex: one.color, isDeep: one.deep)))
		}
		XCTAssertNil(ThemeMaker(hex: "", isDeep: true))
	}

	/// A theme that was made is worn whole, whatever the user had chosen before.
	func testItIsWornAlone() throws {
		var settings = try settings()
		settings.ownTheme(isDark: false)
		settings["themeNight"] = .text("planets")
		settings.wear(try XCTUnwrap(ThemeMaker(hex: "#2060ff", isDeep: true)))
		XCTAssertEqual(settings.text("theme"), "custom")
		XCTAssertEqual(settings.text("cBack"), "#061333")
		for id in ["themeNight", "cFn", "cEnter", "ownScene"] { XCTAssertFalse(settings.isChosen(id), id) }
	}

	/// The theme worn becomes the user's own without a change that shows: the same colors, over the same drawing.
	func testTheThemeWornIsChanged() throws {
		var settings = try settings()
		for (theme, drawn) in [("planets", "planets"), ("paper", "")] {
			settings["theme"] = .text(theme)
			let before = Palette(settings, isDark: false, needsStrongEdge: false)
			settings.ownTheme(isDark: false)
			let after = Palette(settings, isDark: false, needsStrongEdge: false)
			XCTAssertEqual(settings.text("ownScene"), drawn)
			XCTAssertEqual(after.scene, before.scene)
			XCTAssertEqual(
				[after.top, after.back, after.key, after.ink, after.accent].map(\.hex),
				[before.top, before.back, before.key, before.ink, before.accent].map(\.hex))
			XCTAssertEqual(after.special.hex, before.special.hex)
		}
	}
}
