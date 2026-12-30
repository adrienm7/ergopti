// apps/ergoptia/src/ios/tests/unit/VerbEdgesTests.swift

import XCTest

@testable import ErgoptiDictionary

/// The verbs and their subjects where little is known: two words of text alone, or a language that tells nothing of its
/// verbs (VerbEdgesTest.java).
final class VerbEdgesTests: XCTestCase {
	/// French with the rules of the keyboard, some of them changed.
	private func engine(_ was: String = "", _ now: String = "") throws -> WordEngine {
		var toml = try Fixtures.text("words/context.toml")
		if !was.isEmpty {
			let french = try XCTUnwrap(toml.range(of: "[languages.fr]"))
			let at = try XCTUnwrap(toml.range(of: was, range: french.upperBound..<toml.endIndex), was)
			toml.replaceSubrange(at, with: now)
		}
		let (letters, rules) = (try Tiny.letters(), try Rules(toml))
		let words = try Vocabulary(WordFile(path: Fixtures.resources.appendingPathComponent("words/fr.words").path))
		return try WordEngine(
			letters: letters, rules: rules, languages: [words], guards: [words], neighbours: KeyNeighbours([]), user: UserWords(letters, rules))
	}

	private func units(_ text: String) -> Units { Units(text.utf16) }

	private func corrected(_ engine: WordEngine, _ context: Context, _ next: String) -> String? {
		engine.correct(context, next: units(next), .normal)?.text
	}

	func testTwoWordsOfText() throws {
		let engine = try engine()
		func context(_ first: String, _ second: String, _ typed: String) -> Context { Context(units(first), units(second), units(typed)) }
		XCTAssertEqual(corrected(engine, context("", "tu", "a"), "fait"), "as")
		XCTAssertEqual(corrected(engine, context("il", "me", "parles"), "fort"), "parle")
		XCTAssertNil(corrected(engine, context("", "me", "parle"), "fort"))
	}

	/// Without its persons, a language leaves the verbs alone; the rest of its rules goes on.
	func testALanguageThatTellsNothingOfItsVerbs() throws {
		let at = try Tiny.place("tu vont")
		XCTAssertEqual(corrected(try engine(), at, "la"), "vas")
		XCTAssertEqual(try engine().alternatives(at, count: 4).first, "vas")
		let bare = try engine("conjugation_persons = [", "conjugation_persons = []\nunused = [")
		XCTAssertNil(corrected(bare, at, "la"))
		XCTAssertFalse(bare.alternatives(at, count: 4).contains("vas"))
		XCTAssertEqual(corrected(bare, try Tiny.place("la maisonn"), "est"), "maison")
	}

	func testANounOfAPersonNobodyConjugates() throws {
		let at = try Tiny.place("le garçon prends")
		XCTAssertEqual(corrected(try engine(), at, "la"), "prend")
		XCTAssertNil(corrected(try engine("\"il le un", "\"iel le un"), at, "la"))
	}

	/// « s’il vois plaît »: a slip that wrote another word tells more than the verb it happens to be, even where the rules do
	/// not list that word between a subject and its verb.
	func testASlipThatIsTheVerbOfAnother() throws {
		let at = try Tiny.place("s’il vois")
		XCTAssertEqual(corrected(try engine(), at, "plaît"), "vous")
		let listed = "\"l’\", \"lui\", \"leur\", \"y\", \"en\", \"nous\", \"vous\"]"
		XCTAssertEqual(corrected(try engine(listed, listed.replacingOccurrences(of: ", \"vous\"", with: "")), at, "plaît"), "vous")
		XCTAssertEqual(corrected(try engine(), at, "la"), "voit")
	}

	/// The other language tells nothing of its verbs: « on es » is « on se » where the verb follows.
	func testAWordBetweenTheSubjectAndItsVerbInTwoLanguages() throws {
		let toml = try Fixtures.text("words/context.toml")
		let english = try XCTUnwrap(toml.range(of: "[languages.en]"))
		let at = try XCTUnwrap(toml.range(of: "conjugation_persons = [", range: english.upperBound..<toml.endIndex))
		let (letters, rules) = (try Tiny.letters(), try Rules(toml.replacingCharacters(in: at, with: "conjugation_persons = []\nunused = [")))
		let words = try ["en", "fr"].map { try Vocabulary(WordFile(path: Fixtures.resources.appendingPathComponent("words/\($0).words").path)) }
		let engine = try WordEngine(
			letters: letters, rules: rules, languages: words, guards: words, neighbours: KeyNeighbours([]), user: UserWords(letters, rules))
		XCTAssertEqual(corrected(engine, try Tiny.place("je pense que on es"), "voit"), "se")
	}
}
