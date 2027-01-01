// apps/ergoptia/src/ios/tests/unit/DrawnLimitsTests.swift

import ErgoptiDictionary
import XCTest

@testable import KeyboardCore

/// The ends of what may be drawn: no word expected, and the longest one.
final class DrawnLimitsTests: XCTestCase {
	private let keys: [String: SIMD2<Float>] = ["a": [0, 0], "b": [3, 0], "c": [3, 3]]

	private func drawn(_ words: [String], next: [Units: Int] = [:], _ trace: [SIMD2<Float>]) throws -> [String] {
		let drawn = try Drawn(try Letters(Fixtures.text("words/charset.txt")), trees: [])
		try drawn.own(words, [])
		return drawn.find(trace, keys: keys, next: next) { _ in false }
	}

	func testAWordIsDrawnWithoutAnyExpected() throws {
		let trace: [SIMD2<Float>] = [[0, 0], [1.5, 0], [3, 0], [3, 1.5], [3, 3]]
		XCTAssertEqual(try drawn(["ab", "abc"], trace).first, "abc")
		XCTAssertEqual(try drawn(["ab", "abc"], [[0, 0], [1.5, 0], [3, 0]]).first, "ab")
	}

	/// The word expected wins over its neighbor.
	func testAWordExpectedComesFirst() throws {
		let keys: [SIMD2<Float>] = [[0, 0], [3, 0]]
		let words = ["ab", "aab"]
		let usual = try drawn(words, keys)
		let other = try XCTUnwrap(usual.last)
		XCTAssertEqual(try drawn(words, next: [Units(other.utf16): 60], keys).first, other)
	}

	/// Past the longest word looked for, one is not found, and nothing is written out of its place.
	func testAWordTooLongIsNotDrawn() throws {
		// From one key to the other and back, thirty-one times.
		let long = String(repeating: "ab", count: 16)
		let trace = long.map { keys[String($0)]! }
		XCTAssertEqual(try drawn([long], trace), [long])
		XCTAssertEqual(try drawn([long + "a"], trace + [keys["a"]!]), [])
	}
}
