// apps/ergoptia/src/ios/tests/unit/EngineLimitsTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary

/// What only the phones ask of the word engine; what every engine answers alike is in the limits of context.cases.json.
final class EngineLimitsTests: XCTestCase {
	private static let french = try! Vocabulary(WordFile(path: Fixtures.resources.appendingPathComponent("words/fr.words").path))

	private func units(_ text: String) -> Units { Units(text.utf16) }

	private func french(_ user: UserWords? = nil, _ keys: [KeyNeighbours.Key] = []) throws -> WordEngine {
		let (letters, rules) = (try Tiny.letters(), try Rules(Fixtures.text("words/context.toml")))
		return try WordEngine(
			letters: letters, rules: rules, languages: [EngineLimitsTests.french], guards: [EngineLimitsTests.french],
			neighbours: KeyNeighbours(keys), user: user ?? UserWords(letters, rules))
	}

	/// The three rows of an English keyboard, « ; » beside « l », and the space bar below.
	private var qwerty: [KeyNeighbours.Key] {
		[("qwertyuiop", 0), ("asdfghjkl;", 0.25), ("zxcvbnm,./", 0.75)].enumerated().flatMap { row, line in
			line.0.utf16.enumerated().map { KeyNeighbours.Key(letter: $1, left: Float($0) + Float(line.1), top: Float(row), width: 1, height: 1) }
		} + [KeyNeighbours.Key(letter: 0x20, left: 2.5, top: 3, width: 5, height: 1)]
	}

	// ======= Offers =======

	/// The letters after a short start are counted once: the second answer is the first one.
	func testTheLettersToComeAreTheSameTwice() throws {
		let engine = try french()
		let first = engine.nextLetters(try Tiny.place("je b"))
		XCTAssertGreaterThan(first.count, 5)
		XCTAssertEqual(engine.nextLetters(try Tiny.place("je b")), first)
		XCTAssertNotEqual(engine.nextLetters(try Tiny.place("je c")), first)
	}

	func testAWordThatLacksItsAccents() throws {
		let engine = try french()
		XCTAssertTrue(engine.lacksAccents(units("regle")))
		XCTAssertFalse(engine.lacksAccents(units("règle")))
		for word in ["maison", "la", "ou"] { XCTAssertFalse(engine.lacksAccents(units(word)), "\(word) is a word as it is") }
	}

	// ======= Corrections =======

	/// Two words are enough for a subject right before its verb.
	func testTwoWordsOfText() throws {
		let engine = try french()
		func corrected(_ first: String, _ second: String, _ typed: String, _ next: String) -> String? {
			engine.correct(Context(units(first), units(second), units(typed)), next: units(next), .normal)?.text
		}
		XCTAssertEqual(corrected("", "tu", "a", "fait"), "as")
		XCTAssertEqual(corrected("il", "me", "parles", "fort"), "parle")
		XCTAssertNil(corrected("", "me", "parle", "fort"))
	}

	/// A touch that wrote nothing gives its letter only inside the word it is told of.
	func testATouchOutsideTheWordTellsNothing() throws {
		let engine = try french(nil, qwerty)
		let place = try Tiny.place("un jadin")
		// « r » is at (3.5, 0.5): the finger fell just above it.
		let known = engine.correct(place, .normal, strays: [Stray(at: 2, x: 3.5, y: 0.2)])
		XCTAssertEqual(known?.text, "jardin")
		let alone = engine.correct(try Tiny.place("un jadin"), .normal)?.text
		for stray in [Stray(at: 9, x: 3.5, y: 0.2), Stray(at: 2, x: 3.5, y: 0.2, erased: units("1"))] {
			XCTAssertEqual(engine.correct(place, .normal, strays: [stray])?.text, alone)
		}
		XCTAssertNotNil(try french(nil, qwerty.dropLast()).correct(place, .normal, strays: [Stray(at: 2, x: 3.5, y: 0.2)]), "without a space bar")
	}

	// ======= Keys =======

	/// The habit of a finger moves where a key is aimed at, not the key.
	func testAKeyAimedAtBesideItsMiddle() {
		let key = KeyNeighbours.Key(letter: 0x61, left: 0, top: 0, width: 1, height: 1)
		let keys = KeyNeighbours([key.aimed(right: 0.25, below: -0.25)])
		XCTAssertEqual(try XCTUnwrap(KeyNeighbours([key]).square(from: 0x61, 0.5, 0.5)), 0)
		XCTAssertEqual(try XCTUnwrap(keys.square(from: 0x61, 0.75, 0.25)), 0)
		XCTAssertEqual(try XCTUnwrap(keys.square(from: 0x61, 0.5, 0.5)), 0.125)
		XCTAssertFalse(keys.isBesideSpaceBar(0.5, 0.5), "there is none")
	}
}
