// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ScreenVisionMatcherEdgeTests.swift

// ==============================================================================
// MODULE: Screen Vision Matcher Edge Tests
// DESCRIPTION:
// The automatic click goes where the matcher says: the smallest images, a match
// against each side of the screen, two equal matches and a score exactly at the
// tolerance each have one right answer, worked out here by hand.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ScreenVisionMatcherEdgeTests: XCTestCase {
	private typealias Matcher = ScreenVisionMatcher

	private func image(_ rows: [[Int]]) -> ScreenVisionGray { ScreenVisionGray(width: rows[0].count, height: rows.count, pixels: rows.flatMap { $0 }) }
	/// A picture without two alike places, the same at each run.
	private func noise(_ width: Int, _ height: Int, seed: Int = 1) -> ScreenVisionGray {
		var value = seed
		return ScreenVisionGray(width: width, height: height, pixels: (0..<width * height).map { _ in
			value = (value * 1_103_515_245 + 12345) % 2_147_483_648
			return value / 65536 % 256
		})
	}
	private func crop(_ image: ScreenVisionGray, _ x: Int, _ y: Int, _ width: Int, _ height: Int) -> ScreenVisionGray {
		ScreenVisionGray(width: width, height: height, pixels: (0..<height).flatMap { row in
			(0..<width).map { image.pixels[(y + row) * image.width + x + $0] }
		})
	}
	private func paste(_ part: ScreenVisionGray, into image: inout ScreenVisionGray, _ x: Int, _ y: Int) {
		for row in 0..<part.height { for column in 0..<part.width { image.pixels[(y + row) * image.width + x + column] = part.pixels[row * part.width + column] } }
	}
	private func options(threshold: Double = 0.9, scales: [Double] = [1], coarse: Int = 100, margin: Double = 0.3, candidates: Int = 5) -> ScreenVisionMatchOptions {
		ScreenVisionMatchOptions(threshold: threshold, scales: scales, coarseMinPx: coarse, coarseMargin: margin, coarseCandidates: candidates)
	}
	private func assertHit(_ hit: ScreenVisionHit?, _ x: Int, _ y: Int, _ width: Int, _ height: Int, scale: Double = 1, _ name: String = "",
						   line: UInt = #line) {
		XCTAssertEqual(hit.map { [$0.x, $0.y, $0.width, $0.height] }, [x, y, width, height], name, line: line)
		XCTAssertEqual(hit?.scale, scale, name, line: line)
		XCTAssertEqual(hit?.score ?? 0, 1, accuracy: 1e-9, name, line: line)
	}

	func testTheGrayOfAColourIsItsRoundedLuminance() {
		for red in stride(from: 0, through: 255, by: 5) {
			for green in stride(from: 0, through: 255, by: 3) {
				let blue = (red * 7 + green * 13) % 256
				let exact = Double(red) * 0.299 + Double(green) * 0.587 + Double(blue) * 0.114
				guard abs(exact.truncatingRemainder(dividingBy: 1) - 0.5) > 1e-6 else { continue }
				XCTAssertEqual(Matcher.gray(red, green, blue), Int(exact.rounded()), "\(red) \(green) \(blue)")
			}
		}
		// Exactly halfway goes up.
		var halfway = 0
		for red in 0..<256 {
			for green in 0..<256 where (299 * red + 587 * green) % 1000 == 500 {
				halfway += 1
				XCTAssertEqual(Matcher.gray(red, green, 0), (299 * red + 587 * green) / 1000 + 1)
			}
		}
		XCTAssertGreaterThan(halfway, 0)
	}

	func testAnImageTooSmallToShrinkIsRefused() {
		XCTAssertEqual(Matcher.halve(image([[1, 2], [3, 5]])), image([[3]]))
		XCTAssertNil(Matcher.halve(image([[1, 2]])))
		XCTAssertNil(Matcher.halve(image([[1], [2]])))
		XCTAssertNil(Matcher.halve(image([[1, 2], [3, 4]]), ox: 1))
		XCTAssertNil(Matcher.halve(image([[1, 2], [3, 4]]), oy: 1))
		let three = image([[0, 0, 0], [0, 4, 8], [0, 12, 16]])
		XCTAssertEqual(Matcher.halve(three, ox: 1, oy: 1), image([[10]]))
		XCTAssertEqual(Matcher.halve(three), image([[1]]))
		XCTAssertEqual(Matcher.resize(image([[1, 3]]), p: 1, q: 2), nil)
		XCTAssertEqual(Matcher.resize(image([[1], [3]]), p: 1, q: 2), nil)
		XCTAssertEqual(Matcher.resize(image([[1, 3], [5, 7]]), p: 1, q: 2), image([[4]]))
		XCTAssertEqual(Matcher.resize(image([[8]]), p: 3, q: 2), image([[8]]))
	}

	func testAFactorIsOneOfTheKnownOnes() {
		let base = noise(8, 8)
		func size(_ factor: Double, known: [Double] = []) -> [Int]? { Matcher.scale(base, by: factor, known: known).map { [$0.width, $0.height] } }
		XCTAssertEqual(Matcher.scale(base, by: 1), base)
		for (factor, side) in [(2.0, 16), (4, 32), (0.5, 4), (0.25, 2), (0.125, 1), (1.25, 10), (1.5, 12)] { XCTAssertEqual(size(factor), [side, side], "\(factor)") }
		for factor in [0, -1, 0.0625, 3, 1.75, 0.75] { XCTAssertNil(size(factor), "\(factor)") }
		XCTAssertEqual(size(0.75, known: [2, 1.5]), [6, 6])
		XCTAssertEqual(size(1.75, known: [1, 1.75]), [14, 14])
		XCTAssertNil(size(0.75, known: [2, 1]))
		XCTAssertEqual(Matcher.scale(base, by: 1.25), Matcher.resize(base, p: 5, q: 4))
		XCTAssertEqual(Matcher.scale(base, by: 1.5), Matcher.resize(base, p: 3, q: 2))
		XCTAssertEqual(Matcher.scale(image([[7, 9]]), by: 2), image([[7, 7, 9, 9], [7, 7, 9, 9]]))
	}

	func testARatioIsTheReducedFractionOfTwoKnownScales() {
		func ratio(_ capture: Double, _ display: Double, _ known: [Double] = [1, 1.25, 1.5, 2, 10, 1000]) -> [Int]? {
			Matcher.ratio(capture: capture, display: display, known: known).map { [$0.p, $0.q] }
		}
		XCTAssertEqual(ratio(2, 1.5), [3, 4])
		XCTAssertEqual(ratio(1, 1.25), [5, 4])
		XCTAssertEqual(ratio(1.5, 1.5), [1, 1])
		XCTAssertEqual(ratio(1000, 10), [1, 100])
		XCTAssertNil(ratio(3, 1))
		XCTAssertNil(ratio(1, 3))
		for wrong in [0, -1, 1000.01, 1.255] { XCTAssertNil(ratio(1, wrong, [1, wrong]), "\(wrong)"); XCTAssertNil(ratio(wrong, 1, [1, wrong]), "\(wrong)") }
	}

	func testAMatchIsFoundInEveryCornerAndOnTheWholeImage() {
		let screen = noise(12, 9)
		for (x, y) in [(0, 0), (8, 0), (0, 6), (8, 6), (3, 2)] {
			assertHit(Matcher.find(screen, crop(screen, x, y, 4, 3), options()).hit, x, y, 4, 3, "\(x) \(y)")
		}
		assertHit(Matcher.find(screen, screen, options()).hit, 0, 0, 12, 9)
		// Larger than the screen in one direction only.
		XCTAssertNil(Matcher.find(crop(screen, 0, 0, 12, 4), crop(screen, 0, 0, 4, 5), options()).hit)
		XCTAssertNil(Matcher.find(crop(screen, 0, 0, 4, 9), crop(screen, 0, 0, 5, 3), options()).hit)
	}

	func testOfTwoEqualMatchesTheFirstInReadingOrderWins() {
		let part = noise(4, 4, seed: 9)
		for (first, second) in [((1, 2), (9, 2)), ((9, 1), (2, 8)), ((3, 1), (3, 9))] {
			for (one, other) in [(first, second), (second, first)] {
				var screen = ScreenVisionGray(width: 16, height: 14, pixels: Array(repeating: 100, count: 16 * 14))
				paste(part, into: &screen, one.0, one.1)
				paste(part, into: &screen, other.0, other.1)
				assertHit(Matcher.find(screen, part, options()).hit, first.0, first.1, 4, 4, "\(first) \(second)")
				assertHit(Matcher.find(screen, part, options(coarse: 2)).hit, first.0, first.1, 4, 4, "coarse \(first) \(second)")
			}
		}
	}

	func testAScoreAtTheToleranceIsAccepted() {
		let part = image([[0, 10], [20, 30]]), screen = image([[0, 10, 7], [20, 35, 7], [7, 7, 7]])
		let integrals = Matcher.Integrals(screen)
		let score = Matcher.score(screen, integrals, Matcher.Prepared(part)!, 0, 0)
		XCTAssertLessThan(score, 1)
		XCTAssertEqual(Matcher.find(screen, part, options(threshold: score)).hit?.score, score)
		XCTAssertNil(Matcher.find(screen, part, options(threshold: score.nextUp)).hit)
	}

	/// The correlation of a flat place is no match, never an undefined number.
	func testAFlatPlaceScoresNothing() {
		let part = noise(3, 3), flat = ScreenVisionGray(width: 5, height: 5, pixels: Array(repeating: 40, count: 25))
		XCTAssertEqual(Matcher.score(flat, Matcher.Integrals(flat), Matcher.Prepared(part)!, 1, 1), 0)
		XCTAssertNil(Matcher.find(flat, part, options()).hit)
		XCTAssertFalse(Matcher.find(flat, part, options()).uniform)
		XCTAssertTrue(Matcher.isUniform(flat))
		XCTAssertTrue(Matcher.find(part, crop(flat, 0, 0, 2, 2), options()).uniform)
		XCTAssertFalse(Matcher.isUniform(image([[1, 2]])))
	}

	func testTheBestScaleWinsAndAKnownCaptureIsTriedAtItsOwn() {
		let small = noise(6, 6, seed: 3), double = Matcher.double(small)
		var screen = noise(20, 20, seed: 5)
		paste(double, into: &screen, 5, 7)
		for scales in [[1, 2], [2, 1]] as [[Double]] { assertHit(Matcher.find(screen, small, options(threshold: 0.2, scales: scales)).hit, 5, 7, 12, 12, scale: 2) }
		var known = options(scales: [1])
		known.displayScales = [1, 2]
		known.captureScale = 1
		known.displayScale = 2
		assertHit(Matcher.find(screen, small, known).hit, 5, 7, 12, 12, scale: 2)
		known.displayScale = 1
		XCTAssertNil(Matcher.find(screen, small, known).hit)
		assertHit(Matcher.find(small, small, known).hit, 0, 0, 6, 6)
		known.displayScale = 3
		known.scales = [2]
		assertHit(Matcher.find(screen, small, known).hit, 5, 7, 12, 12, scale: 2, "an unknown display falls back to the fixed factors")
	}

	/// The coarse search halves the picture: every pixel position must still be reached.
	func testTheCoarseSearchFindsEveryPosition() {
		let screen = noise(29, 27, seed: 11)
		for (x, y) in [(0, 0), (1, 0), (0, 1), (1, 1), (13, 11), (12, 10), (2, 3), (13, 0), (0, 11)] {
			let part = crop(screen, x, y, 16, 16)
			for coarse in [4, 8, 9] {
				assertHit(Matcher.find(screen, part, options(coarse: coarse, margin: 0.4, candidates: 3)).hit, x, y, 16, 16, "\(x) \(y) \(coarse)")
			}
		}
	}

	func testOnlyTheStrongestCoarsePlacesAreLookedAtAgain() {
		let part = noise(8, 8, seed: 21)
		var screen = ScreenVisionGray(width: 40, height: 10, pixels: Array(repeating: 128, count: 400))
		paste(part, into: &screen, 30, 1)
		// A weaker copy, met first.
		var weaker = part
		for index in stride(from: 0, to: 64, by: 7) { weaker.pixels[index] = 255 - weaker.pixels[index] }
		paste(weaker, into: &screen, 2, 1)
		assertHit(Matcher.find(screen, part, options(threshold: 0.3, coarse: 4, margin: 0.1, candidates: 1)).hit, 30, 1, 8, 8)
		XCTAssertNil(Matcher.find(screen, part, options(threshold: 0.3, coarse: 4, margin: 0.1, candidates: 0)).hit)
		XCTAssertNil(Matcher.find(screen, part, options(threshold: 1.2, coarse: 4, margin: 0.1)).hit, "no coarse place is good enough")
	}
}
