// apps/ergoptia/src/ios/tests/unit/MannersTests.swift

import XCTest

@testable import KeyboardCore

/// What the keyboard must not write, raise or correct although it could: the cases of MannersTest.java and of
/// LeftAloneTest.java, so that both keyboards leave the same texts alone.
final class MannersTests: XCTestCase {
	private let field = Field()

	private func typist(offered: Set<String> = ["fr"]) throws -> Typist {
		Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: try Fixtures.hotstrings(Fixtures.usualFamilies()),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: try Fixtures.words(offered: offered), target: field)
	}

	private func write(_ text: String, _ typist: Typist) { for scalar in text.unicodeScalars { typist.type(String(scalar)) } }

	private func typed(_ text: String, _ expected: String, _ typist: Typist, line: UInt = #line) {
		field.before = ""
		typist.startField()
		write(text, typist)
		XCTAssertEqual(field.before, expected, text, line: line)
	}

	// ======= Names of sites, files and users =======

	func testNamesOfSitesFilesAndUsersAreTold() {
		for text in ["monsite.fr", "rapport.p", "www.ergopti", "#lundi", "@jean", "/start", "https://x", "C:\\temp", "mon_fichier", "v1.2"] {
			XCTAssertTrue(SiteName.has(text), text)
		}
		for text in ["", "#", "/", "bonjour", "fin.", "...a", "et/ou", "peut-être", "l’eau", "12:30", "(a"] {
			XCTAssertFalse(SiteName.has(text), text)
		}
	}

	func testALetterRightAfterTheDotGoesOnWithAName() {
		for (sign, key) in [(".", "f"), (".", "é"), (".", "2"), (":", "/"), ("?", "i")] as [(Unicode.Scalar, Unicode.Scalar)] {
			XCTAssertTrue(SiteName.goesOn(after: sign, key), "\(sign)\(key)")
		}
		for (sign, key) in [(".", " "), (".", "."), (".", ")"), (".", "\n"), (":", "f"), (",", "f")] as [(Unicode.Scalar, Unicode.Scalar)] {
			XCTAssertFalse(SiteName.goesOn(after: sign, key), "\(sign)\(key)")
		}
	}

	func testANameWithADotKeepsItsLetters() throws {
		let typist = try typist()
		for text in ["monsite.fr ", "rapportfinal.pdf ", "prenom.nom@exemple.fr", "andre.martin@exemple.fr", "youtube.com "] {
			typed(text, text, typist)
		}
		// The end of a sentence is judged as before.
		typed("un rapportfinal. ", "un rapport final. ", typist)
	}

	func testNoHotstringInsideAName() throws {
		let typist = try typist()
		for text in ["#youtube ", "@youtube ", "le_youtube "] { typed(text, text, typist) }
		typed("youtube ", "YouTube ", typist)
	}

	// ======= Capitals =======

	private func capitals() -> Capitals {
		Capitals(shortened: ["etc", "cf", "p. ex", "e.g", "z.b", "m", "dr", "sig.ra"], titles: ["m", "dr", "sig.ra"], openings: "«“")
	}

	func testADotThatEndsNothingRaisesNothing() {
		for text in ["du pain, etc. ", "Etc. ", "un fruit, p. ex. ", "(e.g. ", "cf. ", "je ne sais pas... ", "bon… ", "z.B. "] {
			var capitals = capitals()
			XCTAssertFalse(capitals.opens(text, isStart: true), text)
		}
		for text in ["", "Fini. ", "Fini ! ", "un secrétaire. ", "le chef. ", "M. ", "avec le Dr. ", "la sig.ra. ", "12. ", "fetc. "] {
			var capitals = capitals()
			XCTAssertTrue(capitals.opens(text, isStart: true), text)
		}
	}

	func testAFrenchQuoteOpensItsSentence() {
		for text in ["« ", "«\u{00A0}", "Il dit : «\u{202F}", "Fini. « "] {
			var capitals = capitals()
			XCTAssertTrue(capitals.opens(text, isStart: false), text)
		}
		for text in ["le « ", "etc. « ", "un mot ", "a.« ", ""] {
			var capitals = capitals()
			XCTAssertFalse(capitals.opens(text, isStart: false), text)
		}
	}

	func testASmallLetterChosenOnceStaysSmallThere() {
		var capitals = capitals()
		XCTAssertTrue(capitals.opens("Fini. ", isStart: true))
		capitals.typed("a", after: "Fini. ")
		XCTAssertFalse(capitals.opens("Fini. ", isStart: true))
		XCTAssertTrue(capitals.opens("Encore. ", isStart: true), "elsewhere")
		capitals.typed("B", after: "Encore. ")
		XCTAssertTrue(capitals.opens("Encore. ", isStart: true), "a capital is no refusal")
		_ = capitals.opens("Fini. ", isStart: true)
		capitals.typed("3", after: "Fini. ")
		XCTAssertTrue(capitals.opens("Fini. ", isStart: true), "nor is a digit")
		capitals.typed("a", after: "Fini. ")
		capitals.forget()
		XCTAssertTrue(capitals.opens("Fini. ", isStart: true), "another field")
	}

	/// The layer the keyboard opens by itself after a text.
	private func shift(after text: String, _ model: KeyboardModel) -> LayerState {
		field.before = text
		model.typist.moved()
		model.capitalize()
		return model.shift
	}

	func testTheKeyboardRaisesOnlyWhereASentenceStarts() throws {
		let model = try Fixtures.model(field, Fixtures.words())
		model.start(.text)
		for text in ["du pain, etc. ", "un fruit, p. ex. ", "je ne sais pas... ", "le «\u{00A0}"] {
			XCTAssertEqual(shift(after: text, model), .off, text)
		}
		for text in ["", "Fini. ", "Avec M. ", "« ", "Fini. «\u{00A0}"] { XCTAssertEqual(shift(after: text, model), .once, text) }
		var manners = FieldManners()
		manners.hasCapitals = false
		model.start(.text, manners)
		XCTAssertEqual(shift(after: "« ", model), .off, "the field decides")
	}

	func testACapitalRefusedStaysRefused() throws {
		let model = try Fixtures.model(field, Fixtures.words())
		model.start(.text)
		XCTAssertEqual(shift(after: "Fini. ", model), .once)
		func press(_ name: String, _ isKey: (Key) -> Bool) throws { _ = model.press(try XCTUnwrap(model.board.keys.first(where: isKey), name), time: 0) }
		try press("shift") { $0.kind == .shift }
		try press("a") { model.value($0, on: []) == "a" }
		XCTAssertEqual(field.before, "Fini. a")
		try press("back") { $0.kind == .back }
		XCTAssertEqual(field.before, "Fini. ")
		XCTAssertEqual(model.shift, .off)
	}

	/// What one looks for is no sentence.
	func testASearchHasNoCapitalNorPeriod() throws {
		let model = try Fixtures.model(field, Fixtures.words())
		var manners = FieldManners()
		manners.isSearch = true
		model.start(.text, manners)
		XCTAssertEqual(shift(after: "", model), .off)
		write("chat  ", model.typist)
		XCTAssertEqual(field.before, "chat  ")
	}

	// ======= Backspace =======

	func testBackspaceGivesTheTwoSpacesBack() throws {
		let typist = try typist()
		typed("fini  ", "fini. ", typist)
		typist.back()
		XCTAssertEqual(field.before, "fini  ")
		typist.back()
		XCTAssertEqual(field.before, "fini ", "asked once more, they stay")
	}

	func testNoPeriodInAPhoneNumberNorInACode() throws {
		let typist = try typist()
		typed("06 12 34 56 78  ", "06 12 34 56 78  ", typist)
		typed("en 2022  ", "en 2022. ", typist)
		typist.options.takesSpaces = false
		typed("code  ", "code  ", typist)
	}

	/// A letter erased twice and typed back twice is meant.
	func testALetterTypedBackTwiceIsMeant() throws {
		let typist = try typist()
		typed("il faut fiar", "il faut fiar", typist)
		typist.back()
		write("r", typist)
		typist.back()
		write("re ", typist)
		XCTAssertEqual(field.before, "il faut fiare ")
		write("il faut fiar", typist)
		typist.back()
		write("re ", typist)
		XCTAssertEqual(field.before, "il faut fiare il faut faire ")
	}

	/// A field of code asks for no correction, and gets none.
	func testACodeIsLeftAlone() throws {
		let typist = try typist()
		typed("la maisno ", "la maison ", typist)
		typist.options.isProse = false
		typed("la maisno ", "la maisno ", typist)
		XCTAssertFalse(typist.tips().contains { $0.kind == .correction })
	}

	// ======= Spaces =======

	/// Without French, the colon takes the space of a picked word, but a face gives it back.
	func testAFaceKeepsItsDistance() throws {
		let typist = try typist(offered: ["en"])
		for (keys, expected) in [(":)", "hello :)"), (";-)", "hello ;-)"), (": )", "hello: )"), (":a", "hello:a")] {
			field.before = ""
			typist.startField()
			typist.take(Tip(label: "hello", kind: .word, removed: ""))
			XCTAssertEqual(field.before, "hello ")
			write(keys, typist)
			XCTAssertEqual(field.before, expected, keys)
		}
	}

	/// The language of the sentence parts the signs, not that of the phone.
	func testTheSentenceDecidesOfTheSpaceBeforeASign() throws {
		let words = try Fixtures.words(offered: ["fr", "en"])
		XCTAssertEqual(words.spacing(of: "je crois que oui "), .french)
		XCTAssertEqual(words.spacing(of: "I think they know "), .none)
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: Hotstrings(), spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: words, target: field)
		for (text, expected) in [("I think they", "I think they know!"), ("je crois que", "je crois que know !")] {
			field.before = text + " "
			typist.startField()
			typist.take(Tip(label: "know", kind: .word, removed: ""))
			write("!", typist)
			XCTAssertEqual(field.before, expected)
		}
	}

	/// Spaces before the end of a line hide its last word no more than one does.
	func testEnterCorrectsTheLastWordBehindItsSpaces() throws {
		let typist = try typist()
		typist.options.pointsOnDoubleSpace = false
		typed("j’ai manger \n", "j’ai mangé \n", typist)
		typed("j’ai manger  \n", "j’ai mangé  \n", typist)
		typist.back()
		XCTAssertEqual(field.before, "j’ai manger  \n")
	}
}
