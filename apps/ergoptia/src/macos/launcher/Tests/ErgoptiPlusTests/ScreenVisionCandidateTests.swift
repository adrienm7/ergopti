// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ScreenVisionCandidateTests.swift

// ==============================================================================
// MODULE: Screen Vision Candidate Tests
// DESCRIPTION:
// The matcher first looks at a smaller picture and keeps a few places. Which ones
// it keeps, and which one it clicks when several are as good, is the same on each
// system: these are the choices the corpus scenes do not reach.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ScreenVisionCandidateTests: XCTestCase {
	private typealias Matcher = ScreenVisionMatcher

	private func noise(_ width: Int, _ height: Int, seed: Int) -> ScreenVisionGray {
		var value = seed
		return ScreenVisionGray(width: width, height: height, pixels: (0..<width * height).map { _ in
			value = (value * 1_103_515_245 + 12345) % 2_147_483_648
			return value / 65536 % 256
		})
	}
	private func flat(_ width: Int, _ height: Int) -> ScreenVisionGray { ScreenVisionGray(width: width, height: height, pixels: Array(repeating: 128, count: width * height)) }
	private func paste(_ part: ScreenVisionGray, into image: inout ScreenVisionGray, _ x: Int, _ y: Int) {
		for row in 0..<part.height { for column in 0..<part.width { image.pixels[(y + row) * image.width + x + column] = part.pixels[row * part.width + column] } }
	}
	private func options(_ threshold: Double, scales: [Double] = [1], margin: Double = 0, candidates: Int = 1) -> ScreenVisionMatchOptions {
		ScreenVisionMatchOptions(threshold: threshold, scales: scales, coarseMinPx: 4, coarseMargin: margin, coarseCandidates: candidates)
	}
	private func place(_ hit: ScreenVisionHit?) -> [Int]? { hit.map { [$0.x, $0.y] } }

	/// The same picture with the pixels of each 2 x 2 block turned: its half size does not change.
	private func turned(_ image: ScreenVisionGray, everyBlock step: Int = 1) -> ScreenVisionGray {
		var out = image, block = 0
		for y in stride(from: 0, to: image.height, by: 2) {
			for x in stride(from: 0, to: image.width, by: 2) {
				defer { block += 1 }
				guard block % step == 0 else { continue }
				let top = y * image.width + x, bottom = top + image.width
				(out.pixels[top], out.pixels[top + 1], out.pixels[bottom], out.pixels[bottom + 1])
					= (image.pixels[bottom + 1], image.pixels[bottom], image.pixels[top + 1], image.pixels[top])
			}
		}
		return out
	}

	/// The place looked at first is at even pixels; the first one in reading order still wins the only seat.
	func testOfEqualPlacesTheFirstInReadingOrderKeepsTheOnlySeat() {
		let part = noise(8, 8, seed: 5)
		for (first, second) in [((21, 1), (2, 12)), ((1, 2), (20, 2)), ((3, 3), (3, 14)), ((2, 2), (15, 2))] {
			var screen = flat(32, 24)
			paste(part, into: &screen, first.0, first.1)
			paste(part, into: &screen, second.0, second.1)
			XCTAssertEqual(place(Matcher.find(screen, part, options(1)).hit), [first.0, first.1], "\(first) \(second)")
		}
	}

	/// Only the kept places are looked at closely, even when a dropped one was better there.
	func testAPlaceThatLostItsSeatIsNotLookedAt() throws {
		let part = noise(8, 8, seed: 6)
		var nearly = part, screen = flat(32, 24)
		nearly.pixels[0] = 255 - nearly.pixels[0]
		paste(nearly, into: &screen, 2, 2)
		paste(turned(part, everyBlock: 2), into: &screen, 2, 12)
		let one = try XCTUnwrap(Matcher.find(screen, part, options(0.1, margin: 0.1)).hit)
		let two = try XCTUnwrap(Matcher.find(screen, part, options(0.1, margin: 0.1, candidates: 2)).hit)
		XCTAssertEqual(place(one), [2, 12])
		XCTAssertEqual(place(two), [2, 2])
		XCTAssertGreaterThan(two.score, one.score)
	}

	/// A place too unlike the small picture is left out, and the margin says how unlike it may be.
	func testTheMarginDecidesWhichPlacesAreLookedAt() throws {
		let part = noise(8, 8, seed: 7)
		XCTAssertEqual(place(Matcher.find(part, part, options(1)).hit), [0, 0], "exactly at the limit")
		var changed = part
		for index in stride(from: 0, to: 64, by: 9) { changed.pixels[index] = 255 - changed.pixels[index] }
		func score(_ image: ScreenVisionGray, _ template: ScreenVisionGray) throws -> Double {
			Matcher.score(image, Matcher.Integrals(image), try XCTUnwrap(Matcher.Prepared(template)), 0, 0)
		}
		let fine = try score(changed, part), coarse = try score(try XCTUnwrap(Matcher.halve(changed)), try XCTUnwrap(Matcher.halve(part)))
		XCTAssertLessThan(coarse, fine - 0.02)
		XCTAssertNil(Matcher.find(changed, part, options(fine)).hit)
		XCTAssertEqual(place(Matcher.find(changed, part, options(fine, margin: fine - coarse + 0.01)).hit), [0, 0])
	}

	func testTheSmallestContrastIsAPlaceLikeAnother() {
		let part = ScreenVisionGray(width: 2, height: 1, pixels: [0, 1])
		let screen = ScreenVisionGray(width: 4, height: 1, pixels: [7, 7, 7, 8])
		XCTAssertEqual(place(Matcher.find(screen, part, options(1)).hit), [2, 0])
	}

	func testOfTwoSizesAsGoodTheFirstAskedWins() {
		let part = noise(8, 8, seed: 8)
		var screen = flat(40, 20)
		paste(part, into: &screen, 1, 1)
		paste(Matcher.double(part), into: &screen, 20, 2)
		for (scales, expected) in [([1, 2], [1, 1]), ([2, 1], [20, 2])] as [([Double], [Int])] {
			let hit = Matcher.find(screen, part, options(1, scales: scales)).hit
			XCTAssertEqual(place(hit), expected)
			XCTAssertEqual(hit?.scale, scales[0])
		}
	}

	/// Three halvings: each pixel of the smallest picture stands for eight, from any of the sixty-four starts.
	func testEveryStartOfAPictureHalvedThreeTimesIsReached() {
		let part = noise(32, 32, seed: 9)
		for (x, y) in [(0, 0), (6, 1), (7, 7), (3, 6), (5, 4)] {
			var screen = flat(42, 42)
			paste(part, into: &screen, x, y)
			XCTAssertEqual(place(Matcher.find(screen, part, options(1, margin: 0.05)).hit), [x, y])
		}
	}

	/// The smallest picture stands for a few pixels less than the template: some of its last places lie past the
	/// end of the screen, and the search passes over them.
	func testAPlacePastTheEndOfTheScreenIsPassedOver() {
		let part = noise(35, 35, seed: 10)
		for (width, height) in [(43, 60), (60, 43), (43, 43)] {
			var screen = noise(width, height, seed: 11)
			paste(part, into: &screen, 4, 5)
			XCTAssertEqual(place(Matcher.find(screen, part, options(0.99, margin: 3, candidates: 10_000)).hit), [4, 5])
		}
	}
}
