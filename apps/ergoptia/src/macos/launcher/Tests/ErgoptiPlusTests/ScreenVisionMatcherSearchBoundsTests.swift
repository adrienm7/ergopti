// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ScreenVisionMatcherSearchBoundsTests.swift

// ==============================================================================
// MODULE: Screen Vision Matcher Search Bounds Tests
// DESCRIPTION:
// Where the automatic click's search stops, so that it answers as the other
// drivers do: one pixel around a coarse place, every place when nothing can be
// shrunk, the first of two equal scores, the factor's own way of shrinking.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ScreenVisionMatcherSearchBoundsTests: XCTestCase {
	private typealias Matcher = ScreenVisionMatcher

	private func noise(_ width: Int, _ height: Int, seed: Int) -> ScreenVisionGray {
		var value = seed
		return ScreenVisionGray(width: width, height: height, pixels: (0..<width * height).map { _ in
			value = (value * 1_103_515_245 + 12345) % 2_147_483_648
			return value / 65536 % 256
		})
	}
	private func flat(_ width: Int, _ height: Int, _ value: Int = 100) -> ScreenVisionGray {
		ScreenVisionGray(width: width, height: height, pixels: Array(repeating: value, count: width * height))
	}
	private func paste(_ part: ScreenVisionGray, into image: inout ScreenVisionGray, _ x: Int, _ y: Int) {
		for row in 0..<part.height { for column in 0..<part.width { image.pixels[(y + row) * image.width + x + column] = part.pixels[row * part.width + column] } }
	}
	private func options(threshold: Double = 0.5, coarse: Int = 100, margin: Double = 0.3, candidates: Int = 5) -> ScreenVisionMatchOptions {
		ScreenVisionMatchOptions(threshold: threshold, scales: [1], coarseMinPx: coarse, coarseMargin: margin, coarseCandidates: candidates)
	}

	/// Each of these screens holds a better place two pixels from the strongest coarse one, in another direction.
	func testACoarsePlaceIsRefinedOnePixelAroundOnly() {
		for (seed, x, y) in [(13, 0, 4), (18, 6, 7), (21, 8, 5)] {
			let hit = Matcher.find(noise(16, 16, seed: seed), noise(8, 8, seed: seed + 10_000),
								   options(threshold: -1, coarse: 4, margin: 0, candidates: 1)).hit
			XCTAssertEqual(hit.map { [$0.x, $0.y] }, [x, y], "screen \(seed)")
		}
	}

	func testATemplateTooSmallToShrinkIsLookedForEverywhere() {
		let part = noise(8, 8, seed: 4)
		var screen = flat(20, 20)
		paste(part, into: &screen, 7, 9)
		let hit = Matcher.find(screen, part, options(candidates: 0)).hit
		XCTAssertEqual(hit.map { [$0.x, $0.y] }, [7, 9], "no candidate is needed without a coarse pass")
	}

	/// The same excess in one of two equal pixels of the template scores the same in full and not when halved,
	/// so the later copy can be looked at first: the earlier one still wins.
	func testOfTwoEqualScoresTheFirstInReadingOrderWinsWhateverTheCoarseOrder() {
		var part = noise(8, 8, seed: 31)
		let one = 9, two = 44
		part.pixels[two] = part.pixels[one]
		var first = part, second = part
		first.pixels[one] += 60
		second.pixels[two] += 60
		for (left, right) in [((2, 2), (16, 2)), ((16, 2), (2, 14)), ((4, 2), (4, 14))] {
			for copies in [(first, second), (second, first)] {
				var screen = flat(28, 26)
				paste(copies.0, into: &screen, left.0, left.1)
				paste(copies.1, into: &screen, right.0, right.1)
				let integrals = Matcher.Integrals(screen), prepared = Matcher.Prepared(part)!
				XCTAssertEqual(Matcher.score(screen, integrals, prepared, left.0, left.1), Matcher.score(screen, integrals, prepared, right.0, right.1))
				let hit = Matcher.find(screen, part, options(coarse: 4)).hit
				XCTAssertEqual(hit.map { [$0.x, $0.y] }, [left.0, left.1], "\(left) \(right)")
			}
		}
	}

	func testAFlatTemplateLargerThanTheImageWasNeverScored() {
		for (width, height) in [(5, 3), (3, 5)] {
			let answer = Matcher.find(noise(4, 4, seed: 2), flat(width, height), options())
			XCTAssertNil(answer.hit)
			XCTAssertFalse(answer.uniform, "\(width) x \(height)")
		}
	}

	/// A power of two halves step by step, rounding each time, even between two known display scales.
	func testAKnownRatioThatIsAPowerOfTwoStillShrinksByHalves() throws {
		let image = noise(16, 16, seed: 6)
		let halved = try XCTUnwrap(Matcher.halve(try XCTUnwrap(Matcher.halve(image))))
		XCTAssertNotEqual(Matcher.resize(image, p: 1, q: 4), halved, "the two roundings differ on this image")
		XCTAssertEqual(Matcher.scale(image, by: 0.25, known: [1, 4]), halved)
	}

	func testAFactorBesideOneIsNotOne() {
		XCTAssertNil(Matcher.scale(noise(4, 4, seed: 1), by: 1 + 1e-10, known: [1, 2]))
	}
}
