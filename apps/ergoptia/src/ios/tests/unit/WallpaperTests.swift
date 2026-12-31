// apps/ergoptia/src/ios/tests/unit/WallpaperTests.swift

import XCTest

@testable import KeyboardCore

/// The picture of the wallpaper stands where Android puts it, and leaves with its theme.
final class WallpaperTests: XCTestCase {
	private struct Cases: Decodable { let cases: [Laid] }

	private struct Laid: Decodable {
		let name: String
		let picture, screen, keys, place: [Double]
		let zoom, across, down: Int
	}

	func testItStandsWhereAndroidPutsIt() throws {
		func size(_ sides: [Double]) -> Wallpaper.Size { .init(sides[0], sides[1]) }
		let file = Fixtures.out.appendingPathComponent("cases/wallpaper_vectors.json")
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file)).cases
		XCTAssertGreaterThan(cases.count, 5)
		for one in cases {
			let place = Wallpaper(zoom: one.zoom, across: one.across, down: one.down)
				.place(size(one.picture), screen: size(one.screen), keys: size(one.keys))
			for (wanted, found) in zip(one.place, [place.left, place.top, place.size.width, place.size.height]) {
				XCTAssertEqual(wanted, found, accuracy: 0.02, one.name)
			}
		}
	}

	func testItIsLaidAnewAndLeavesWithItsTheme() throws {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		XCTAssertFalse(settings.leaveWallpaper())
		settings["wallZoom"] = .number(200)
		settings.wearWallpaper()
		XCTAssertTrue(settings.hasWallpaper)
		XCTAssertEqual(Wallpaper(settings), Wallpaper(zoom: 100, across: 0, down: 0))
		XCTAssertTrue(settings.leaveWallpaper())
		XCTAssertEqual(settings.text("back"), "")
	}
}
