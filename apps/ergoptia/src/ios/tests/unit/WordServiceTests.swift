// apps/ergoptia/src/ios/tests/unit/WordServiceTests.swift

import XCTest

@testable import KeyboardCore

/// The words the keyboard expects and gives back, asked directly: « œ », the words sent away, what no language has.
final class WordServiceTests: XCTestCase {
	func testTheWordAtTheEndKeepsItsJoinedLetters() throws {
		let words = try Fixtures.words()
		XCTAssertEqual(words.word("mon cœur"), "cœur")
		XCTAssertEqual(words.word("l’Œuvre"), "Œuvre")
		XCTAssertEqual(words.word("mon "), "")
	}

	/// « œ » is typed on purpose; only the letter after it may have come too early.
	func testAWordWithJoinedLettersIsPutInOrder() throws {
		let words = try Fixtures.words()
		XCTAssertEqual(words.correct("mon cœru"), "cœur")
		XCTAssertNil(words.correct("mon cœur"))
		XCTAssertNil(words.correct("mon cœxu"))
		XCTAssertNil(words.correct("mon zœzuzu"), "in order or not, no language has it")
		XCTAssertNil(try Fixtures.words(offered: ["en"]).correct("mon cœru"), "no French, no « œ »")
	}

	/// « ma sœur » is known by what French says after it, and it tells the word before what it was.
	func testAWordWithJoinedLettersIsAWordLikeAnother() throws {
		let words = try Fixtures.words()
		XCTAssertTrue(words.knows("Sœur"))
		XCTAssertTrue(words.suggest("ma sœur ", max: 5).contains("aînée"))
		XCTAssertEqual(words.suggest("un œil ", max: 1), ["sur"])
		XCTAssertEqual(words.correct("Ma regle", next: .word("cœur")), "règle")
		XCTAssertNil(words.correct("Ma regle", next: .word("xqzt")))
	}

	func testTheLanguageOfATextIsTold() throws {
		XCTAssertEqual(try Fixtures.words(offered: ["fr"]).written("anything"), "fr", "who writes one language writes it")
		let both = try Fixtures.words(offered: ["fr", "en"])
		XCTAssertEqual(both.written("je suis dans la maison "), "fr")
		XCTAssertEqual(both.written("this is what they would have "), "en")
		XCTAssertNil(both.written(""))
	}

	func testNothingIsAskedForNothing() throws {
		let words = try Fixtures.words()
		XCTAssertEqual(words.suggest("je ", max: 0), [])
		XCTAssertEqual(words.alternatives("maison", max: 0), [])
		XCTAssertFalse(words.alternatives("maison", max: 3).isEmpty)
	}

	/// A word sent away is neither offered, nor taken by a key, nor written by a correction, until it is typed and kept again.
	func testAWordSentAwayIsWrittenByNothing() throws {
		let words = try Fixtures.words()
		for _ in 0..<3 { words.learn("je vois zorblax") }
		XCTAssertEqual(words.learned(from: "zor"), "zorblax")
		XCTAssertNil(words.learned(from: "xqz"))
		words.ban("Zorblax")
		XCTAssertNil(words.learned(from: "zor"))
		XCTAssertEqual(words.words, [])
		XCTAssertEqual(words.correct("Ma regle"), "règle")
		words.ban("règle")
		XCTAssertNil(words.correct("Ma regle"))
		XCTAssertNil(try Fixtures.words(learned: words.learned).correct("Ma regle"), "the next time too")
		words.keep("Règle")
		XCTAssertEqual(words.correct("Ma regle"), "règle")
	}

	/// What was learned under a banned name comes back in a saved text: it is still not taken.
	func testALearnedWordThatIsSentAwayIsNotTaken() throws {
		let words = try Fixtures.words()
		for _ in 0..<3 { words.learn("je vois zorblax") }
		let again = try Fixtures.words(learned: words.learned + "banned\tzorblax\n")
		XCTAssertNil(again.learned(from: "zor"))
	}

	func testTheLettersToCome() throws {
		let next = try Fixtures.words().nextLetters("bonjou")
		XCTAssertEqual(next.max { $0.value < $1.value }?.key, "r")
		XCTAssertLessThanOrEqual(next.values.reduce(0, +), 1.001)
	}

	func testATraceTooShortDrawsNothing() throws {
		let words = try Fixtures.words(drawn: ["fr"])
		XCTAssertEqual(try words.drawn([[0, 0]], keys: ["a": [0, 0]], after: "", names: []), [])
		XCTAssertEqual(try Fixtures.words().drawn([[0, 0], [1, 1]], keys: ["a": [0, 0]], after: "", names: []), [], "turned off")
	}

	/// Signs of another writing are no word, and tell nothing of the words around them.
	func testAWordOfAnotherWritingIsUnknown() throws {
		let words = try Fixtures.words()
		XCTAssertFalse(words.knows("日本"))
		XCTAssertTrue(words.knows("maison"))
		XCTAssertFalse(words.isSameButAccents("日本", "日本"))
		XCTAssertTrue(words.isSameButAccents("regle", "règle"))
		XCTAssertFalse(words.isSameButAccents("regle", "regla"))
	}

	/// The word after the next one is judged only when a language has it.
	func testAWordThatNoLanguageHasTellsNothingBeyond() throws {
		let words = try Fixtures.words()
		let known = words.correct("il", typed: "ils", next: .word("mange"), beyond: .open)
		XCTAssertEqual(words.correct("il", typed: "ils", next: .word("mange"), beyond: .word("xqzt")), known)
		XCTAssertNil(words.correct("sa", typed: "sa", next: .word("xqzt")))
	}

	/// A word left before its end is no longer way to write a shorter one.
	func testABegunWordIsNotCutShort() throws {
		let words = try Fixtures.words()
		for text in ["les dictionn", "les environn", "les publiqu"] { XCTAssertNil(words.correct(text), text) }
	}

	func testTwoPartsWithJoinedLettersStayApart() throws {
		let words = try Fixtures.words()
		XCTAssertNil(words.joined("cœ ur", first: "cœ", next: .open))
		XCTAssertEqual(words.joined("bon jour", first: "bon", next: .open), "bonjour")
	}

	/// A key that writes two letters says nothing of where each finger aimed: the word is judged without touches.
	func testAKeyOfSeveralLettersEndsWhatTheTouchesTell() throws {
		let words = try Fixtures.words()
		words.place([.init(letter: 0x61, left: 0, top: 0, width: 1, height: 1), .init(letter: 0x7A, left: 1, top: 0, width: 1, height: 1)])
		words.touch("a", x: 0.95, y: 0.5)
		words.touch("qu", x: 0.95, y: 0.5)
		XCTAssertEqual(words.correct("Ma regle"), "règle")
	}
}
