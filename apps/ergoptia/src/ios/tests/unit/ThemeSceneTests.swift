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

	private struct Cases: Decodable {
		struct Picture: Decodable {
			let w, h: Int
			let ground: Tone
			let spots: [Spot]
		}

		struct Spot: Decodable {
			let place: [Int]
			let tone: Tone

			init(from decoder: Decoder) throws {
				var all = try decoder.unkeyedContainer()
				place = try (0..<4).map { _ in try all.decode(Int.self) }
				tone = try all.decode(Tone.self)
			}
		}

		struct Case: Decodable {
			let picture: String
			let key: [Double]
			let fill, sign: Tone
			let contrast: Double
			let percent: Int
		}

		let pictures: [String: Picture]
		let cases: [Case]
	}

	private func behind(_ picture: Cases.Picture) -> Behind {
		func bytes(_ tone: Tone) -> [UInt8] { [tone.red, tone.green, tone.blue, 1].map { UInt8(($0 * 255).rounded()) } }
		var pixels = (0..<picture.w * picture.h).flatMap { _ in bytes(picture.ground) }
		for spot in picture.spots {
			for y in spot.place[1]..<spot.place[1] + spot.place[3] {
				for x in spot.place[0]..<spot.place[0] + spot.place[2] {
					let at = (y * picture.w + x) * 4
					pixels.replaceSubrange(at..<at + 4, with: bytes(spot.tone))
				}
			}
		}
		return pixels.withUnsafeBufferPointer { Behind($0, width: picture.w, height: picture.h, row: picture.w * 4) }
	}

	/// The cases both phones answer alike.
	func testAKeyHidesWhatItsLetterNeeds() throws {
		let all = try JSONDecoder().decode(
			Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/key_opacity_vectors.json")))
		XCTAssertGreaterThan(all.cases.count, 10)
		for item in all.cases {
			let picture = try XCTUnwrap(all.pictures[item.picture])
			let percent = behind(picture).opacity(
				left: item.key[0], top: item.key[1], right: item.key[2], bottom: item.key[3], fill: item.fill, sign: item.sign,
				contrast: item.contrast)
			XCTAssertEqual(percent, item.percent, "\(item)")
		}
	}
}
