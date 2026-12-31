// apps/ergoptia/src/ios/tests/unit/CountryTests.swift

import ErgoptiDictionary
import XCTest

@testable import KeyboardCore

/// What follows the language of the sentence, the country of the user and what they never want written: the cases of
/// CountryTest.java.
final class CountryTests: XCTestCase {
	private let field = Field()

	func testEnglishIsWrittenAsInItsCountry() throws {
		let before = "I think this is their favorit"
		XCTAssertEqual(try Fixtures.words(offered: ["en"]).correct(before), "favorite")
		let british = try Fixtures.words(offered: ["en"]) { $0["wordsEnglish"] = .text("gb") }
		XCTAssertEqual(british.correct(before), "favourite")
		XCTAssertNil(british.correct("I think this is their favorite"), "what is typed is right in both")
		XCTAssertTrue(british.suggest("I think they like the colo", max: 12).contains("colour"))
		XCTAssertFalse(british.suggest("I think they like the colo", max: 12).contains("color"))
		XCTAssertEqual(try Fixtures.words(offered: ["en"], phone: ["en-GB"]).correct(before), "favourite", "as the phone says")
		let american = try Fixtures.words(offered: ["en"], phone: ["en-GB"]) { $0["wordsEnglish"] = .text("us") }
		XCTAssertEqual(american.correct(before), "favorite", "the choice of the user comes first")
	}

	func testTheCountryOfThePhoneIsTheFirstChoice() throws {
		let settings = try Fixtures.settings()
		XCTAssertEqual(Region.country(of: "en", settings, phone: ["fr-FR", "en-AU", "en-US"]), "au")
		XCTAssertEqual(Region.country(of: "de", settings, phone: ["en-AU"]), "")
		XCTAssertEqual(Region.country(of: "fr", settings, phone: ["fr"]), "")
		let (rules, letters) = (try Rules(Fixtures.text("words/context.toml")), try Letters(Fixtures.text("words/charset.txt")))
		let swiss = try XCTUnwrap(Region("de", country: "ch", rules))
		XCTAssertEqual(swiss.write("Straße", letters), "Strasse")
		XCTAssertEqual(swiss.write("Haus", letters), "Haus")
		XCTAssertNil(try Region("de", country: "de", rules))
		XCTAssertNil(try Region("de", country: "", rules))
		let british = try XCTUnwrap(Region("en", country: "au", rules))
		XCTAssertEqual(british.write("Color", letters), "Colour")
		XCTAssertEqual(british.write("laboratory", letters), "laboratory", "a word that only starts so")
	}

	/// Quebec leaves a space before « : » and « » » alone.
	func testQuebecKeepsItsSigns() throws {
		XCTAssertEqual(try Fixtures.words().spacing(of: "je crois "), .french)
		XCTAssertEqual(try Fixtures.words(phone: ["fr-CA"]).spacing(of: "je crois "), .canadian)
		XCTAssertEqual(try Fixtures.words(offered: ["en"], phone: ["fr-CA"]).spacing(of: "I think "), .none)
		let spaces = try Fixtures.spaces()
		XCTAssertTrue(spaces.isTakenBack(by: "!", "je crois ", spacing: .canadian))
		XCTAssertFalse(spaces.isTakenBack(by: ":", "je crois ", spacing: .canadian))
		XCTAssertFalse(spaces.isTakenBack(by: "!", "je crois ", spacing: .french))
	}

	/// A language whose corrections are only offered keeps what is typed, and the others are still corrected.
	func testEachLanguageIsCorrectedOrNot() throws {
		func typed(_ text: String, _ words: WordService) throws -> String {
			field.before = ""
			let typist = Typist(
				layout: try Fixtures.layout("ergopti"), hotstrings: Hotstrings(), spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: words, target: field)
			for scalar in text.unicodeScalars { typist.type(String(scalar)) }
			return field.before
		}
		let english = "I think they beleive "
		XCTAssertEqual(try typed(english, Fixtures.words(offered: ["fr", "en"])), "I think they believe ")
		func french() throws -> WordService { try Fixtures.words(offered: ["fr", "en"]) { $0["wordsFix_en"] = .flag(false) } }
		XCTAssertEqual(try typed(english, french()), english)
		XCTAssertEqual(try typed("il faut fiare attention ", french()), "il faut faire attention ")
	}

	/// Coarse words are words like any other, until the user hides them; typed, they stay.
	func testCoarseWordsAreHiddenOnRequest() throws {
		let usual = try Fixtures.words()
		XCTAssertTrue(usual.suggest("oh puta", max: 8).contains("putain"))
		XCTAssertEqual(usual.correct("oh putian"), "putain")
		let mild = try Fixtures.words { $0["wordsMild"] = .flag(true) }
		XCTAssertFalse(mild.suggest("oh puta", max: 8).contains("putain"))
		XCTAssertNotEqual(mild.correct("oh putian"), "putain")
		XCTAssertNil(mild.correct("oh putain"), "typed as it is, it stays")
		XCTAssertEqual(mild.correct("oh putaiin"), "putain", "a letter held too long is still the word of the user")
	}

	/// A word of both languages is hidden only when it is coarse in the one where it is usual.
	func testAWordIsCoarseWhereItIsUsual() throws {
		func offers(_ coarse: [String: String]) throws -> Bool {
			var manners = WordService.Manners()
			manners.coarse = coarse
			return try Fixtures.words(offered: ["fr", "en"], manners).suggest("the tabl", max: 12).contains("table")
		}
		XCTAssertTrue(try offers(["fr": "table"]))
		XCTAssertFalse(try offers(["fr": "table", "en": "table"]))
	}

	/// With one language there is nothing to tell apart.
	func testOneLanguageAlone() throws {
		XCTAssertEqual(try Fixtures.words(offered: ["fr", "en"]).language("I think they "), "en")
		XCTAssertEqual(try Fixtures.words(offered: ["fr", "en"]).language("je crois que "), "fr")
		XCTAssertNil(try Fixtures.words(offered: ["en"]).language("I think they "))
		XCTAssertTrue(try Fixtures.words(offered: ["en"]) { $0["wordsFix_en"] = .flag(false) }.fixes("I think they "))
	}
}
