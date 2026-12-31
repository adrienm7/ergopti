// apps/ergoptia/src/ios/tests/unit/ThemeSceneTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The pictures of the themes as they are read, and how much of them a key hides.
final class ThemeSceneTests: XCTestCase {
	private static let sizes: [(width: Double, height: Double)] = [(390, 290), (1024, 330)]

	func testEveryPictureIsRead() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		let scenes = catalog.readyThemes.map(\.scene).filter { !$0.isEmpty }
		XCTAssertGreaterThan(scenes.count, 70)
		for name in scenes {
			let text = try Fixtures.text("scenes/\(name).txt")
			let read = try ThemeSceneTests.sizes.map { try ThemeScene(text, width: $0.width, height: $0.height) }
			XCTAssertEqual(read.map(\.height), [700, 360], name)
			for scene in read {
				XCTAssertGreaterThan(scene.marks.count, 2, name)
			}
		}
	}

	func testALineOfEachKind() throws {
		let text = """
			D sun
			C ff0000 50
			F M0 0L10 0Q1 2 3 4C1 2 3 4 5 6Z
			E
			L 0 0 0 700 0 000000 100 100 ffffff 20
			B
			S 2.5 M0 0L-5 9
			O 1 2 3 4 5 6.5
			U sun 10 20 150 -90
			R 5 6 7 0 0000ff 100 100 0000ff 0

			C ffffff 100
			B
			"""
		let scene = try ThemeScene(text, width: 100, height: 70)
		let (black, white) = (ThemeScene.Shade(tone: .black, alpha: 1), ThemeScene.Shade(tone: .white, alpha: 0.2))
		let blue = Tone(hex: "0000ff")!
		XCTAssertEqual(
			scene.marks,
			[
				.paint(.linear([0, 0], [0, 700], [.init(place: 0, shade: black), .init(place: 1, shade: white)])), .all,
				.stroke(2.5, [.move([0, 0]), .line([-5, 9])]),
				.dots([.init(center: [1, 2], radius: 3), .init(center: [4, 5], radius: 6.5)]),
				.symbol(
					[
						.paint(.color(.init(tone: Tone(hex: "ff0000")!, alpha: 0.5))),
						.fill([.move([0, 0]), .line([10, 0]), .quad([1, 2], [3, 4]), .cubic([1, 2], [3, 4], [5, 6]), .close])
					], [.init(point: [10, 20], size: 1.5, angle: -90)]),
				.paint(.radial([5, 6], 7, [.init(place: 0, shade: .init(tone: blue, alpha: 1)), .init(place: 1, shade: .init(tone: blue, alpha: 0))]))
			])
		XCTAssertEqual(try ThemeScene(text, width: 1000, height: 300).marks.count, 2, "a wide keyboard has its own picture")
		let place = scene.covering(width: 500, height: 700)
		XCTAssertEqual([place.scale, place.left, place.top], [1, -250, 0])
	}

	func testWhatIsNoPictureIsRefused() {
		for wrong in ["X", "C zz 100", "C ffffff x", "F M0 0L5", "F A1", "U sun 0 0 100 0", "D sun\nB"] {
			XCTAssertThrowsError(try ThemeScene("\(wrong)\n\nB", width: 10, height: 10), wrong)
		}
		XCTAssertThrowsError(try ThemeScene("B", width: 10, height: 10), "one picture alone")
	}

	private struct Cases<Case: Decodable>: Decodable {
		let cases: [Case]

		static func read(_ file: String) throws -> [Case] {
			let all = try JSONDecoder().decode(Self.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/\(file).json"))).cases
			XCTAssertGreaterThan(all.count, 10)
			return all
		}
	}

	private struct Hidden: Decodable {
		let low, high, fill, sign: Tone
		let contrast: Double
		let from, percent: Int
	}

	private struct Line: Decodable {
		let back, top, fill, ink, line: Tone
		let low, high: Tone?
		let strong: Bool
		let percent: Int
	}

	private func bytes(_ tone: Tone) -> [UInt8] { [tone.red, tone.green, tone.blue, 1].map { UInt8(($0 * 255).rounded()) } }

	/// The cases both phones answer alike.
	func testAKeyHidesWhatItsLetterNeeds() throws {
		for item in try Cases<Hidden>.read("key_opacity_vectors") {
			// Two lines of one point, each with a point that belongs to no picture after it.
			let pixels = [item.low, .white, item.high, .black].flatMap(bytes)
			let behind = pixels.withUnsafeBufferPointer { Behind($0, width: 1, height: 2, row: 8) }
			XCTAssertEqual(behind, Behind(low: item.low, high: item.high))
			let percent = behind.opacity(fill: item.fill, sign: item.sign, contrast: item.contrast, from: item.from)
			XCTAssertEqual(percent, item.percent, "\(item)")
		}
	}

	/// The line around a key, as Android draws it.
	func testTheLineAroundAKey() throws {
		for item in try Cases<Line>.read("key_edge_vectors") {
			var own = Palette.Own()
			(own.back, own.top, own.key, own.ink) = (item.back, item.top, item.fill, item.ink)
			var palette = Palette(.custom, .glow, edge: item.strong ? .strong : .auto, own: own, isDark: true)
			if let low = item.low, let high = item.high { palette.behind = Behind(low: low, high: high) }
			let line = try XCTUnwrap(palette.edge(of: item.fill, item.percent))
			for (one, other) in zip(bytes(line), bytes(item.line)) { XCTAssertLessThanOrEqual(abs(Int(one) - Int(other)), 1, "\(item): \(line.hex)") }
		}
	}

	/// The letters and the commands hide a picture alike, and enough for all of them.
	func testEveryKeyOfABoardHidesThePictureAlike() {
		let palette = Palette(.violet, .glow, isDark: true).overPicture()
		let behind = Behind(low: .black, high: .white)
		let percent = palette.opacity(over: behind, from: 30)
		XCTAssertGreaterThan(percent, 30)
		XCTAssertLessThan(percent, 100)
		for (fill, ink) in [(palette.key, palette.ink), (palette.special, palette.dress(.hide).ink)] {
			XCTAssertEqual(behind.opacity(fill: fill, [ink], from: percent), percent)
		}
		XCTAssertEqual(palette.opacity(over: behind, from: 100), 100)
		// A sign in color asks for less than a letter of the same key would.
		let sign = Tone(hex: "8a8a8a")!
		XCTAssertLessThan(behind.opacity(fill: .black, [sign], from: 30), behind.opacity(fill: .black, sign: sign, contrast: 7, from: 30))
	}
}
