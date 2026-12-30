// apps/ergoptia/src/ios/tests/unit/EngineLimitsTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary

/// What the word engine does with a text that holds no word, a word nobody may offer, and what few sentences show.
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

	func testNothingIsOfferedForWhatIsNoWord() throws {
		let engine = try french()
		for text in ["l''", "je 日", "je bOn"] { XCTAssertEqual(engine.suggest(try Tiny.place(text), .normal).map(\.text), [], text) }
		XCTAssertEqual(engine.nextLetters(try Tiny.place("je 日")), [:])
		XCTAssertEqual(engine.alternatives(try Tiny.place("je "), count: 3), [])
	}

	/// The letters after a short start are counted once: the second answer is the first one.
	func testTheLettersToComeAreTheSameTwice() throws {
		let engine = try french()
		let first = engine.nextLetters(try Tiny.place("je b"))
		XCTAssertGreaterThan(first.count, 5)
		XCTAssertEqual(engine.nextLetters(try Tiny.place("je b")), first)
		XCTAssertNotEqual(engine.nextLetters(try Tiny.place("je c")), first)
	}

	/// A word that is never offered is written by no correction either.
	func testAWordNeverOfferedIsNoCorrection() throws {
		let engine = try french()
		XCTAssertEqual(engine.correct(try Tiny.place("Ma regle"), .normal)?.text, "règle")
		engine.setCoarse(["fr": [units("règle")]])
		XCTAssertNil(engine.correct(try Tiny.place("Ma regle"), .normal))
		XCTAssertEqual(engine.correct(try Tiny.place("Ma maisno"), .normal)?.text, "maison", "the others are")
		XCTAssertEqual(engine.correct(try Tiny.place("Je mange desbananes"), .normal)?.text, "des bananes", "two words as well")
	}

	func testAWordThatLacksItsAccents() throws {
		let engine = try french()
		XCTAssertTrue(engine.lacksAccents(units("regle")))
		XCTAssertFalse(engine.lacksAccents(units("règle")))
		for word in ["maison", "la", "ou"] { XCTAssertFalse(engine.lacksAccents(units(word)), "\(word) is a word as it is") }
	}

	// ======= Corrections =======

	func testASoundHeldIsNoMistake() throws {
		let engine = try french()
		for text in ["il fait brrr", "je dis pfff", "il fait vrrrrr", "il fait hmmmmm"] { XCTAssertNil(engine.correct(try Tiny.place(text), next: Context.start, .eager), text) }
	}

	/// A word that only the user has is right, whatever comes next.
	func testAWordOfTheUserStays() throws {
		let (letters, rules) = (try Tiny.letters(), try Rules(Fixtures.text("words/context.toml")))
		let user = try UserWords(letters, rules)
		XCTAssertNotNil(try french(user).correct(Tiny.place("la maisno"), next: units("est"), .eager))
		for _ in 0..<5 { user.learn(try Tiny.place(""), units("maisno")) }
		XCTAssertNil(try french(user).correct(Tiny.place("la maisno"), next: units("est"), .eager))
	}

	/// « manges-tu » asks: « tu » is not the subject of what follows.
	func testAQuestionHasItsSubjectAfterItsVerb() throws {
		let engine = try french()
		XCTAssertEqual(engine.correct(try Tiny.place("alors tu a"), next: units("fait"), .normal)?.text, "as")
		XCTAssertNil(engine.correct(try Tiny.place("alors manges tu a"), next: units("fait"), .normal))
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

	/// Of two letters that may be doubled by mistake, none says which: the word is left as it is.
	func testTwoDoubledLettersAreNotGuessed() throws {
		let engine = try Tiny.engine(dictionary: Tiny.dictionary(frequent: "60\tballote balotte", lexicon: "ba\tballote balotte"), context: Tiny.context(others: 2))
		XCTAssertNil(engine.correct(try Tiny.place("mot ballotte"), .quiet))
		let one = try Tiny.engine(dictionary: Tiny.dictionary(frequent: "60\tballote", lexicon: "ba\tballote"), context: Tiny.context(others: 1))
		XCTAssertEqual(one.correct(try Tiny.place("mot ballotte"), .quiet)?.text, "ballote")
	}

	/// « cote » is « coté » or « cotes »: what a list alone says of the first weighs less than the word seen there.
	func testAFormSeenThereIsLikelierThanAnAccentOnlyListed() throws {
		func made(_ pairs: String) throws -> String? {
			let engine = try Tiny.engine(
				dictionary: Tiny.dictionary(frequent: "60\tcotes", lexicon: "co\tcote cotes", accents: "cote\tcoté"),
				context: Tiny.context(words: "70:les est\n60:cotes\n0:cote", pairs: pairs))
			return engine.correct(try Tiny.place("les cote"), next: units("est"), .eager)?.text
		}
		XCTAssertEqual(try made("^\t60:0\n0\t80:2\n2\t80:1"), "cotes")
	}

	/// Two words are one after a mark as well as in a sentence.
	func testTwoWordsAreOneAfterAMark() throws {
		XCTAssertEqual(try french().join(Tiny.place("oui, maint enant"), .normal)?.text, "maintenant")
		XCTAssertEqual(try french().join(Tiny.place("un bon jour"), next: units("de"), .quiet)?.text, nil)
		XCTAssertNil(try french().join(Tiny.place("jour"), .normal), "no word stands before")
	}

	// ======= Signs =======

	/// « ;e suis »: the finger missed a letter for the sign beside it.
	func testASignInThePlaceOfALetter() throws {
		let engine = try french(nil, qwerty)
		XCTAssertEqual(engine.mend("bonjou;", next: Context.start, .normal)?.text, nil)
		XCTAssertEqual(engine.mend("il est ;à", next: units("bas"), .eager)?.text, "là")
		for text in ["q.", "ï."] { XCTAssertNil(engine.mend(text, next: units("bas"), .eager), "a letter and its dot") }
		XCTAssertNil(engine.mend("日'", next: units("bas"), .eager))
		XCTAssertNil(engine.mend("😀;a", next: units("bas"), .eager), "nothing tells what stands before the sign")
		XCTAssertNil(engine.mend("日;a", next: units("bas"), .eager))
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
