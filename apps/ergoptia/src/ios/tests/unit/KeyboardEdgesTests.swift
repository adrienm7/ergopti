// apps/ergoptia/src/ios/tests/unit/KeyboardEdgesTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary
@testable import KeyboardCore

/// The keyboard where something is missing: a field the application took back, a key that writes nothing, a sentence in no
/// language; and the search of a word from keys of several letters where its languages or its keys end.
final class KeyboardEdgesTests: XCTestCase {
	private func key(_ model: KeyboardModel, _ kind: KeyKind) throws -> Key { try XCTUnwrap(model.board.keys.first { $0.kind == kind }, "\(kind)") }

	// ======= The keyboard =======

	/// Left alone, the text stays as it was typed until the user asks again.
	func testTheTextLeftAlone() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words()) { $0["caps"] = .flag(false) }
		model.start(.text)
		func written(_ text: String) -> String {
			field.before = ""
			model.typist.moved()
			for letter in text { model.typist.type(String(letter)) }
			return field.before
		}
		XCTAssertFalse(model.isQuiet)
		model.leaveAlone(false)
		XCTAssertEqual(written("ma regle "), "ma règle ")
		for _ in 0..<2 {
			model.leaveAlone(true)
			XCTAssertTrue(model.isQuiet)
			XCTAssertEqual(written("ma regle "), "ma regle ")
		}
		model.leaveAlone(false)
		XCTAssertEqual(written("ma regle "), "ma règle ")
	}

	/// The button that leaves the text alone is there where something would change it.
	func testWhereTheTextMayBeLeftAlone() throws {
		let model = try Fixtures.model(Field(), nil)
		model.start(.text)
		XCTAssertTrue(model.takesQuiet)
		model.show(.signs)
		XCTAssertTrue(model.takesQuiet)
		model.show(.emojis)
		XCTAssertFalse(model.takesQuiet)
		model.show(.letters)
		var code = FieldManners()
		code.isCode = true
		model.start(.text, code)
		XCTAssertFalse(model.takesQuiet, "a field of code changes nothing by itself")
		model.start(.address)
		XCTAssertFalse(model.takesQuiet)
	}

	/// The application closed its field while a text was selected there: a sign that goes around it writes nowhere, and the
	/// keyboard goes on in the next field.
	func testASignAroundASelectionInAFieldThatCloses() throws {
		final class Closing: TextTarget {
			var asked = 0
			var before: String { "" }
			var after: String { "" }
			var selected: String? {
				asked += 1
				return asked == 1 ? "mot" : nil
			}
			func insert(_ text: String) {}
			func deleteBackward() {}
			func move(_ characters: Int) {}
		}
		let wraps = try Wraps(json: Data(Fixtures.text("wraps.json").utf8))
		func typist(_ target: TextTarget) throws -> Typist {
			let typist = Typist(
				layout: try Fixtures.layout("ergopti"), hotstrings: Hotstrings(), spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: nil,
				wraps: wraps, target: target)
			typist.options.wraps = Set(wraps.groups)
			return typist
		}
		let closing = Closing()
		let one = try typist(closing)
		for sign in ["(", "\"", "a"] { one.type(sign) }
		XCTAssertGreaterThan(closing.asked, 0)
		var field: Field? = Field()
		field?.selected = "mot"
		let two = try typist(XCTUnwrap(field))
		field = nil
		two.type("(")
		XCTAssertEqual(two.line, "", "the field is gone")
	}

	/// Shift held as a layer, tapped twice quickly: the capitals stay, as with a Shift that is only pressed.
	func testTwoTapsOnAHeldShift() throws {
		for isMomentary in [true, false] {
			let model = try Fixtures.model(Field(), nil) { ($0["momentary"], $0["caps"]) = (.flag(isMomentary), .flag(false)) }
			model.start(.text)
			let shift = try key(model, .shift)
			func tap(_ time: Double) {
				if model.isHeld(shift) {
					model.hold(.shift)
					XCTAssertFalse(model.release(.shift))
				}
				_ = model.press(shift, time: time)
			}
			tap(10)
			XCTAssertEqual(model.shift, .once)
			tap(10.2)
			XCTAssertEqual(model.shift, .locked, "\(isMomentary)")
			tap(20)
			XCTAssertEqual(model.shift, .off)
		}
	}

	func testALongPressOnAKeyWithoutSigns() throws {
		let model = try Fixtures.model(Field(), nil)
		model.start(.address)
		XCTAssertEqual(model.signs(over: try key(model, .space)), [])
		XCTAssertEqual(model.signs(over: try key(model, .back)), [])
		let text = try XCTUnwrap(model.board.keys.last { $0.kind == .text })
		XCTAssertEqual(model.signs(over: text).first, model.value(text))
		XCTAssertEqual(model.value(text), FieldKeys.end)
	}

	func testBackspaceSlidesWhereNoFieldIsLeft() throws {
		var gone: Field? = Field()
		let model = try Fixtures.model(gone!, Fixtures.words(offered: ["fr", "en"])) { $0["languageCue"] = .flag(true) }
		model.start(.text)
		gone?.before = "je pense que nous allons "
		XCTAssertEqual(model.language, Language(code: "fr"))
		gone = nil
		XCTAssertNil(model.language, "nothing tells it")
		model.landOnBack()
		model.eraseWords(3)
		model.endErasing()
		XCTAssertFalse(model.isInWord)
		XCTAssertEqual(model.nextWord, 0)
	}

	/// The words of the keys are offered while the word is theirs, then those of the text.
	func testTheOffersOnKeysOfSeveralLetters() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words()) {
			$0.layout = "board-twelve"
			$0["caps"] = .flag(false)
		}
		model.setWidth(390, centerMargin: 0)
		model.start(.text)
		XCTAssertEqual(model.tips(), model.typist.tips())
		let group = try XCTUnwrap(model.board.keys.first { model.certain($0) == ["a", "b", "c"] })
		model.press(group, .side(nil), time: 1)
		XCTAssertEqual(model.tips().first?.kind, .correction)
		XCTAssertEqual(model.tips().first?.label, field.before)
		field.before = "un mot "
		XCTAssertEqual(model.tips(), model.typist.tips(), "the cursor went elsewhere")
	}

	func testTheUsualKeysOfferWhatTheTextTells() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words())
		model.start(.text)
		field.before = "bonj"
		model.typist.moved()
		XCTAssertTrue(model.tips().contains { $0.label == "bonjour" })
		XCTAssertEqual(model.tips(), model.typist.tips())
	}

	func testTheLightIsOnNoKeyOfAnotherBoard() throws {
		let model = try Fixtures.model(Field(), nil, pause: HandClock()) { $0.layout = "board-scan" }
		model.setWidth(390, centerMargin: 0)
		model.start(.text)
		_ = model.pressScan(time: 1)
		XCTAssertEqual(model.big?.scan?.isRunning, true)
		XCTAssertFalse(model.isLit(Key(kind: .character, code: "k0", text: nil, x: 99, y: 99, width: 1)))
	}

	// ======= A word from keys of several letters =======

	private func search(_ codes: [String], user: ((UserWords) throws -> Void)? = nil) throws -> KeySearch {
		let (letters, rules) = (try Letters(Fixtures.text("words/charset.txt")), try Rules(Fixtures.text("words/context.toml")))
		let known = try UserWords(letters, rules)
		try user?(known)
		return try KeySearch(
			letters: letters, rules: rules,
			languages: codes.map { try Vocabulary(WordFile(path: Fixtures.resources.appendingPathComponent("words/\($0).words").path)) }, user: known)
	}

	private func found(_ search: KeySearch, _ keys: [String], after before: String = "", count: Int = 5) throws -> [String] {
		search.clear()
		keys.forEach(search.add)
		return search.words(try Tiny.place(before), count: count).map(\.text)
	}

	func testTheLastKeyIsTakenBack() throws {
		let search = try search(["fr"])
		search.remove()
		XCTAssertEqual(search.count, 0, "there is none to take back")
		let one = try found(search, ["abc"])
		XCTAssertFalse(one.isEmpty)
		search.add("def")
		XCTAssertEqual(search.count, 2)
		search.remove()
		XCTAssertEqual(search.words(try Tiny.place(""), count: 5).map(\.text), one)
		search.remove()
		XCTAssertEqual(search.count, 0)
		XCTAssertEqual(try found(search, ["abc"]), one, "and the word begins anew")
	}

	/// The words before say which language goes on, and a word known in two languages has the better score of both.
	func testTheLanguageOfTheWordsBefore() throws {
		let search = try search(["fr", "en"])
		let keys = ["tuv", "ghi", "def"]
		let english = try found(search, keys, after: "I think that all of ")
		XCTAssertEqual(english.first, "the")
		XCTAssertEqual(Set(english).count, english.count, "no word twice")
		XCTAssertNotEqual(try found(search, keys, after: "je pense que nous avons ").first, "the")
		// « цвет » is of neither language: it says nothing.
		XCTAssertFalse(try found(search, keys, after: "цвет ").isEmpty)
	}

	func testAnAccentToldForCertainIsTheOnlyOne() throws {
		let search = try search(["fr"])
		let keys = ["def", "tuv", "def"]
		XCTAssertTrue(try found(search, keys, count: 20).contains("été"))
		let certain = try found(search, ["é", "tuv", "def"], count: 20)
		XCTAssertTrue(certain.contains("été"))
		XCTAssertTrue(certain.allSatisfy { $0.lowercased().hasPrefix("é") }, "\(certain)")
	}

	/// « l’ » stands before a vowel, and goes on with the keys that follow.
	func testAnElisionGoesOn() throws {
		let search = try search(["fr"])
		let words = try found(search, ["jkl", "def", "abc", "tuv"], count: 30)
		XCTAssertTrue(words.contains { $0.hasPrefix("l’e") || $0.hasPrefix("l'e") || $0.hasPrefix("j’e") }, "\(words)")
		XCTAssertFalse(words.contains { $0.hasPrefix("l’f") || $0.hasPrefix("l’d") }, "\(words)")
	}

	/// A word of the user's own comes first where the keys allow it, and nowhere else.
	func testAWordOfTheUser() throws {
		let search = try search(["fr"]) { user in user.restore(Units("dzfgé".utf16), times: 50, isKept: false) }
		let keys = ["def", "xyz", "def", "ghi", "def"]
		XCTAssertEqual(try found(search, keys).first, "dzfgé")
		XCTAssertFalse(try found(search, ["abc", "xyz", "def", "ghi", "def"]).contains("dzfgé"))
		XCTAssertFalse(try found(search, keys + ["abc"]).contains("dzfgé"), "it is shorter")
	}

	/// A word of the dictionary the user types often comes before those as likely.
	func testAWordOfTheDictionaryUsedOften() throws {
		let keys = ["mno", "mno", "tuv"]
		let usual = try found(search(["fr"]), keys)
		let last = try XCTUnwrap(usual.last)
		XCTAssertNotEqual(usual.first, last)
		let used = try found(search(["fr"]) { user in user.restore(Units(last.utf16), times: 5000, isKept: false) }, keys)
		XCTAssertLessThan(try XCTUnwrap(used.firstIndex(of: last)), usual.count - 1)
	}

	/// The rules may name an elision that the words lack: it begins nothing.
	func testAnElisionThatIsNoWord() throws {
		let (letters, toml) = (try Letters(Fixtures.text("words/charset.txt")), try Fixtures.text("words/context.toml"))
		let from = try XCTUnwrap(toml.range(of: "[languages.fr]"))
		let was = try XCTUnwrap(toml.range(of: "elisions = [", range: from.upperBound..<toml.endIndex))
		let rules = try Rules(toml.replacingCharacters(in: was, with: "elisions = [\"qx\", "))
		let words = try Vocabulary(WordFile(path: Fixtures.resources.appendingPathComponent("words/fr.words").path))
		let search = try KeySearch(letters: letters, rules: rules, languages: [words], user: UserWords(letters, rules))
		XCTAssertEqual(try found(search, ["q", "x", "abc"]), [])
		XCTAssertTrue(try found(search, ["jkl", "abc"], count: 9).contains { $0.hasPrefix("l’") }, "the others still do")
	}

	/// A word of two languages is written as in the country of the one that is typed.
	func testAWordOfTwoLanguagesInItsCountry() throws {
		let words = try Fixtures.words(offered: ["fr", "en"], phone: ["en-GB"])
		XCTAssertEqual(words.correct("I think that we should go to the cneter"), "centre")
		XCTAssertEqual(words.correct("I think that we should go tothe"), "to the", "two words are of no country")
		let american = try Fixtures.words(offered: ["fr", "en"], phone: ["en-US"])
		XCTAssertEqual(american.correct("I think that we should go to the cneter"), "center")
	}

	// ======= The words of the user =======

	func testAWordThatCannotBeLearnedIsNotRestored() throws {
		let (letters, rules) = (try Tiny.letters(), try Fixtures.text("words/context.toml"))
		let user = try UserWords(letters, Rules(rules))
		user.restore(Units("цвет".utf16), times: 3, isKept: false)
		XCTAssertEqual(user.all(), [])
		let most = try Rules(rules).number("learning.max_entries")
		let few = try UserWords(letters, Rules(rules.replacingOccurrences(of: "max_entries = \(most)", with: "max_entries = 2")))
		for word in ["zorblax", "plouf", "splotch"] { few.restore(Units(word.utf16), times: word.count, isKept: false) }
		XCTAssertEqual(few.all().count, 2, "the least used one left")
	}
}
