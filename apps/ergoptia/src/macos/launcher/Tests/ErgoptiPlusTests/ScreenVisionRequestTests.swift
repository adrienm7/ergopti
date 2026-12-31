// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ScreenVisionRequestTests.swift

// ==============================================================================
// MODULE: Screen Vision Request Tests
// DESCRIPTION:
// The helper that looks for a picture on the screen reads its scales from a
// request. A scale near zero divided by zero, which ended the helper without an
// answer: such a request is refused, and the matcher itself knows no such scale.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ScreenVisionRequestTests: XCTestCase {
	/// The options of a sound request, as JSON gives them, with some replaced.
	private func options(_ changes: [String: Any] = [:]) throws -> ScreenVisionMatchOptions? {
		let sound: [String: Any] = ["threshold": 0.92, "scales": [1, 0.5, 1.2], "coarse_min_px": 6, "coarse_margin": 0.15,
			"coarse_candidates": 8, "display_scales": [1, 1.25, 3]]
		let data = try JSONSerialization.data(withJSONObject: sound.merging(changes) { $1 })
		return ScreenVisionMatchOptions(request: try JSONSerialization.jsonObject(with: data))
	}

	func testAScaleNearZeroIsNoKnownScale() {
		for scale in [1e-9, 1e-12] {
			XCTAssertNil(ScreenVisionMatcher.ratio(capture: scale, display: scale, known: [scale]))
		}
		let smallest = ScreenVisionMatcher.ratio(capture: 0.01, display: 1, known: [0.01, 1])
		XCTAssertEqual(smallest?.p, 100)
		XCTAssertEqual(smallest?.q, 1)
		let picture = ScreenVisionGray(width: 5, height: 5, pixels: Array(0..<25))
		XCTAssertNil(ScreenVisionMatcher.scale(picture, by: 1.2, known: [1e-9]))
	}

	func testARequestWithAnImpossibleScaleIsRefused() throws {
		for scale in [1e-9, 0, -1, 1.001, 1000.01] {
			XCTAssertNil(try options(["display_scales": [1, scale]]), "a screen at \(scale)")
		}
		for scale in [0, -0.5] {
			XCTAssertNil(try options(["scales": [1, scale]]), "a picture at \(scale)")
		}
		XCTAssertNil(try options(["scales": [Double]()]))
	}

	func testASoundRequestIsReadAsItIsWritten() throws {
		let read = try XCTUnwrap(try options())
		XCTAssertEqual(read.threshold, 0.92)
		XCTAssertEqual(read.scales, [1, 0.5, 1.2])
		XCTAssertEqual(read.coarseMinPx, 6)
		XCTAssertEqual(read.coarseMargin, 0.15)
		XCTAssertEqual(read.coarseCandidates, 8)
		XCTAssertEqual(read.displayScales, [1, 1.25, 3])
		XCTAssertNil(read.captureScale)
		XCTAssertNil(read.displayScale)
		for edge in [0.01, 1000] { XCTAssertEqual(try options(["display_scales": [edge]])?.displayScales, [edge]) }
	}

	func testTheKnownScalesMayBeMissingButNothingElse() throws {
		let sound: [String: Any] = ["threshold": 0.5, "scales": [2], "coarse_min_px": 2, "coarse_margin": 0, "coarse_candidates": 1]
		XCTAssertEqual(ScreenVisionMatchOptions(request: sound)?.displayScales, [])
		for name in sound.keys {
			var lacking = sound
			lacking[name] = nil
			XCTAssertNil(ScreenVisionMatchOptions(request: lacking), name)
		}
		XCTAssertNil(ScreenVisionMatchOptions(request: nil))
	}

	func testAPictureThatWouldOutgrowTheScreenIsNeverEnlarged() {
		// Each doubling takes four times the memory: made first and measured after, this one ends the helper.
		let template = ScreenVisionGray(width: 4, height: 4, pixels: Array(0..<16))
		var screen = ScreenVisionGray(width: 8, height: 9, pixels: (0..<72).map { $0 * 37 % 251 })
		for row in 0..<8 { for column in 0..<8 { screen.pixels[row * 8 + column] = template.pixels[row / 2 * 4 + column / 2] } }
		func hit(_ scales: [Double]) -> ScreenVisionHit? {
			ScreenVisionMatcher.find(screen, template, ScreenVisionMatchOptions(threshold: 0.99, scales: scales, coarseMinPx: 100,
				coarseMargin: 0.1, coarseCandidates: 1)).hit
		}
		let twice = hit([1_099_511_627_776, 2])
		XCTAssertEqual(twice, ScreenVisionHit(x: 0, y: 0, width: 8, height: 8, score: twice?.score ?? 0, scale: 2))
		XCTAssertNil(hit([1_099_511_627_776]))
	}

	func testAPictureLargerThanTheScreenIsStillFoundOnceItIsShrunk() {
		for (width, height) in [(18, 4), (4, 18), (18, 18)] {
			let template = ScreenVisionGray(width: width, height: height, pixels: (0..<width * height).map { $0 / width / 2 * 90 + $0 % width / 2 * 7 })
			let screen = ScreenVisionMatcher.halve(template).map { half -> ScreenVisionGray in
				// The shrunk picture in the corner of a screen of nine by nine.
				var pixels = [Int](repeating: 0, count: 81)
				for row in 0..<half.height { for column in 0..<half.width { pixels[row * 9 + column] = half.pixels[row * half.width + column] } }
				return ScreenVisionGray(width: 9, height: 9, pixels: pixels)
			}
			let hit = screen.flatMap {
				ScreenVisionMatcher.find($0, template, ScreenVisionMatchOptions(threshold: 0.99, scales: [0.5], coarseMinPx: 100,
					coarseMargin: 0.1, coarseCandidates: 1)).hit
			}
			XCTAssertEqual(hit.map { [$0.x, $0.y, $0.width, $0.height] }, [0, 0, width / 2, height / 2], "\(width) by \(height)")
		}
	}
}
