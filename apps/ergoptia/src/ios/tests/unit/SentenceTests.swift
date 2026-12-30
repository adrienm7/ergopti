// apps/ergoptia/src/ios/tests/unit/SentenceTests.swift

import XCTest

@testable import KeyboardCore

/// What the end of a sentence tells of its last word, and the space that cut a word in two: the cases of
/// SentenceTest.java, so that both keyboards write the same.
final class SentenceTests: XCTestCase {
	private let field = Field()

	private func typist(learned: String = "") throws -> Typist {
		Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: try Fixtures.hotstrings(Fixtures.usualFamilies()),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: try Fixtures.words(learned: learned), target: field)
	}

	private func typed(_ text: String, _ expected: String, _ typist: Typist, line: UInt = #line) {
		field.before = ""
		typist.startField()
		for scalar in text.unicodeScalars { typist.type(String(scalar)) }
		XCTAssertEqual(field.before, expected, text, line: line)
	}

	func testTheEndOfTheSentenceTellsWhatTheWordWas() throws {
		let typist = try typist()
		typed("j’ai manger.", "j’ai mangé.", typist)
		typed("j’ai manger?", "j’ai mangé?", typist)
		typed("j’ai manger ", "j’ai manger ", typist)
		typed("je vais manger.", "je vais manger.", typist)
		// The space of French comes first, and Backspace gives back what was typed.
		typed("j’ai manger\u{202F}!", "j’ai mangé\u{202F}!", typist)
		typed("j’ai manger !", "j’ai mangé !", typist)
		typist.back()
		XCTAssertEqual(field.before, "j’ai manger !")
		typed("j’ai manger.", "j’ai manger.", typist)
	}

	/// What changes before a word tells of it in turn: a sentence is put right whole, and Backspace gives it back.
	func testAWholeGroupAgreesInOneGo() throws {
		let typist = try typist()
		typed("les voiture son rouge.", "les voitures sont rouges.", typist)
		typist.back()
		XCTAssertEqual(field.before, "les voitures son rouge.")
		typed("les photos que j’ai prises hier ", "les photos que j’ai prises hier ", typist)
		let other = try self.typist()
		typed("les voiture son rouge et ", "les voitures sont rouges et ", other)
		typed("il faut que tu fais la vaisselle ", "il faut que tu fasses la vaisselle ", other)
	}

	func testAWordCutInTwoIsOne() throws {
		let typist = try typist()
		typed("bon jour ", "bonjour ", typist)
		typed("Bon jour ", "Bonjour ", typist)
		typed("c’est impor tant.", "c’est important.", typist)
		typed("un bon livre ", "un bon livre ", typist)
		// The first half was corrected on the way: « import » expects no « tant », but « peu » expects « de ».
		typed("un pru de pain ", "un peu de pain ", typist)
		// A dash is there on purpose.
		typed("bon-jour ", "bon-jour ", typist)
	}

	/// The space bar takes a letter of the row above it, of which the keyboard tells the place.
	func testASpaceHitForALetterIsThatLetter() throws {
		let words = try Fixtures.words()
		let space: UInt16 = 0x20
		words.place(
			"wxcvbn".utf16.enumerated().map {
				.init(letter: $0.element, left: Float($0.offset) + 1, top: 2, width: 1, height: 1)
			} + [.init(letter: space, left: 3, top: 3, width: 4, height: 1)])
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: try Fixtures.hotstrings(Fixtures.usualFamilies()),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: words, target: field)
		typed("sans pou oir dire ", "sans pouvoir dire ", typist)
		// A first part that is a word asks for more proof.
		typed("la ille est ", "la ille est ", typist)
	}

	func testADotThatShortensEndsNoSentence() throws {
		let words = try Fixtures.words()
		XCTAssertFalse(words.startsSentence("des pommes, etc. "))
		XCTAssertFalse(words.startsSentence("voir p. ex. "))
		XCTAssertTrue(words.startsSentence("le film. "))
	}

	/// Backspace parts the two words again: they stay two from then on, the next time the keyboard opens too.
	func testTwoWordsGivenBackStayTwo() throws {
		let words = try Fixtures.words()
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: try Fixtures.hotstrings(Fixtures.usualFamilies()),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: words, target: field)
		typed("bon jour ", "bonjour ", typist)
		typist.back()
		XCTAssertEqual(field.before, "bon jour ")
		typed("bon jour ", "bon jour ", typist)
		typed("impor tant ", "important ", typist)
		typed("bon jour ", "bon jour ", try self.typist(learned: words.learned))
		XCTAssertFalse(words.words.contains("bon jour"))
	}

	/// Words everybody types often are judged as on the first day.
	func testUseDoesNotBlindTheCorrection() throws {
		let typist = try typist()
		for _ in 0..<5 {
			typed("je vais manger ce soir ", "je vais manger ce soir ", typist)
			typed("un bon livre pour ce jour ", "un bon livre pour ce jour ", typist)
		}
		typed("j’ai manger ce soir.", "j’ai mangé ce soir.", typist)
		typed("j’ai manger.", "j’ai mangé.", typist)
		typed("bon jour ", "bonjour ", typist)
	}

	/// Enter sends what the field holds in many applications: its last word is corrected before.
	func testEnterCorrectsTheLastWord() throws {
		let typist = try typist()
		typed("j’ai manger\n", "j’ai mangé\n", typist)
		typist.back()
		XCTAssertEqual(field.before, "j’ai manger\n", "Backspace gives the word back")
		typed("un regle\n", "un règle\n", typist)
		// The application sent it: nothing is there to take back.
		field.before = "x"
		typist.undo()
		XCTAssertEqual(field.before, "x")
		field.before = ""
		typist.back()
		XCTAssertEqual(field.before, "")
		typist.options.correctsBeforeEnter = false
		typed("une regle\n", "une regle\n", typist)
		typed("une regle ", "une règle ", typist)
	}

	func testTurnedOffNothingIsChanged() throws {
		let typist = try typist()
		typist.options.correction = .offer
		typed("j’ai manger !", "j’ai manger !", typist)
		typed("bon jour ", "bon jour ", typist)
	}
}
