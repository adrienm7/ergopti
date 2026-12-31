// apps/ergoptia/src/ios/tests/unit/TypistLimitsTests.swift

import XCTest

@testable import KeyboardCore

/// What the keys write where something is missing or refused: no words, a field that is gone, a word given back, an
/// offer nobody may take.
final class TypistLimitsTests: XCTestCase {
	private let field = Field()

	private func typist(_ hotstrings: Hotstrings? = nil, words: WordService?, target: TextTarget? = nil) throws -> Typist {
		Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: try hotstrings ?? Fixtures.hotstrings(["french_magickey"]),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: words, target: target ?? field)
	}

	private func type(_ text: String, _ typist: Typist) { for c in text { typist.type(String(c)) } }

	private func own(_ lines: String) throws -> Hotstrings {
		let hotstrings = Hotstrings()
		try hotstrings.add(lines: lines)
		return hotstrings
	}

	// ======= Without words, without a field =======

	func testWithoutWordsTheKeysStillWriteAndReplace() throws {
		let typist = try typist(words: nil)
		type("regle bjr★", typist)
		XCTAssertEqual(field.before, "regle bonjour ", "nothing is corrected, the hotstring is written")
		type("!", typist)
		XCTAssertEqual(field.before, "regle bonjour!", "without words, French is not known to be written")
		(field.before, field.after) = ("re", "gle")
		typist.moved()
		XCTAssertTrue(typist.tips().allSatisfy { if case .hotstring = $0.kind { return true } else { return false } })
		XCTAssertFalse(typist.canDraw)
		XCTAssertEqual(typist.nextLetters(), [:])
	}

	/// French parts its signs by a no-break space; without words, nothing tells that this is French.
	func testASignIsTiedWhereFrenchIsKnownAlone() throws {
		for (words, written) in [(try Fixtures.words(), "oui\u{202F}!"), (nil, "oui !")] {
			let typist = try typist(words: words)
			typist.options.tiesSigns = true
			field.before = ""
			type("oui !", typist)
			XCTAssertEqual(field.before, written)
		}
	}

	/// The application may take its field back between two touches.
	func testAFieldThatIsGoneTakesNothing() throws {
		var gone: Field? = Field()
		let typist = try typist(words: Fixtures.words(), target: gone)
		gone?.before = "Ma regle"
		typist.enter()
		XCTAssertEqual(gone?.before, "Ma règle\n")
		weak var left = gone
		gone = nil
		XCTAssertNil(left, "the keyboard does not keep the field of an application")
		typist.back()
		type("bjr★", typist)
		typist.backWord()
		XCTAssertFalse(typist.recase(isHeld: true))
		let counter = TypingCounter(Statistics(), rules: try StatisticsRules(json: Data(Fixtures.text("statistics.json").utf8)))
		counter.listens = true
		typist.counter = counter
		for toEnd in [true, false] { typist.eraseLine(toEnd: toEnd) }
		XCTAssertEqual(counter.statistics.sum(days: 1, until: Date()).keys, 0, "a line that is gone is not erased")
		XCTAssertFalse(typist.isStarReady)
		XCTAssertFalse(typist.tips().contains { $0.kind == .correction })
	}

	func testTheKeysOfAPictureWriteNowhere() throws {
		let nowhere = NoText()
		let typist = try typist(words: nil, target: nowhere)
		type("bjr★ a", typist)
		typist.back()
		nowhere.move(3)
		nowhere.deleteBackward()
		XCTAssertEqual([nowhere.before, nowhere.after], [" ", ""])
		XCTAssertNil(nowhere.selected)
	}

	// ======= Replacements =======

	/// The application removes a whole sign where the abbreviation begins inside it: what stood before stays.
	func testAReplacementThatBeginsInsideASignKeepsItsBeginning() throws {
		let typist = try typist(own("\u{301}★\t!\t2\t1\n"), words: nil)
		typist.options.hasSpaceAfterStar = false
		field.before = "e\u{301}"
		typist.type("★")
		XCTAssertTrue(field.before.isSame(as: "e!"), field.before)
	}

	/// A hotstring that only spells the word another way is not written again once the word was given back.
	func testAWordGivenBackIsNotSpelledAgain() throws {
		for correction in [Typist.Options.Correction.auto, .off] {
			field.before = ""
			let typist = try typist(own("zorg\tzork\t1\t1\nzarg\tzark lu\t1\t1\n"), words: Fixtures.words())
			typist.options.correction = correction
			type("zorg ", typist)
			XCTAssertEqual(field.before, "zork ")
			typist.back()
			XCTAssertEqual(field.before, "zorg ")
			typist.back()
			type(" ", typist)
			XCTAssertEqual(field.before, correction == .auto ? "zorg " : "zork ", "\(correction)")
			field.before = ""
			typist.startField()
			type("zarg ", typist)
			XCTAssertEqual(field.before, "zark lu ", "two words are no spelling: the hotstring writes them")
		}
	}

	func testAHotstringThatWritesNothingIsTakenBack() throws {
		let typist = try typist(own("zz★\t\t2\t1\n"), words: nil)
		typist.options.hasSpaceAfterStar = false
		type("a zz★", typist)
		XCTAssertEqual(field.before, "a ")
		typist.back()
		XCTAssertEqual(field.before, "a zz")
	}

	func testTheStarRepeatsWhenNothingLearnedBeginsSo() throws {
		let typist = try typist(words: Fixtures.words())
		typist.options.taker = .star
		type("zor★", typist)
		XCTAssertEqual(field.before, "zorr")
	}

	/// The typist removes the space it wrote, then the hotstring, in one undo.
	func testAnUndoTakesTheSpaceToo() throws {
		let typist = try typist(words: nil)
		typist.undo()
		XCTAssertEqual(field.before, "", "nothing to take back")
		type("bjr★", typist)
		XCTAssertEqual(field.before, "bonjour ")
		typist.undo()
		XCTAssertEqual(field.before, "bjr")
		typist.redo()
		XCTAssertEqual(field.before, "bonjour")
		typist.redo()
		XCTAssertEqual(field.before, "bonjour", "once")
	}

	// ======= Words removed =======

	func testAtTheStartOfALineTheLineIsRemoved() throws {
		let typist = try typist(words: nil)
		field.before = "un\n"
		typist.backWord()
		XCTAssertEqual(field.before, "un")
		field.before = "un ;:! "
		typist.backWord()
		XCTAssertEqual(field.before, "un ", "signs go together, without the word before")
		field.before = ""
		typist.backWord()
		XCTAssertEqual(field.before, "")
	}

	/// An accent that is a sign of its own goes with its letter.
	func testAWordWithAnAccentApartIsRemovedWhole() throws {
		let typist = try typist(words: nil)
		for word in ["cafe\u{301}", "re\u{301}sume\u{301} ", "❤️"] {
			field.before = "un " + word
			typist.backWord()
			XCTAssertEqual(field.before, "un ")
		}
	}

	// ======= Addresses =======

	func testBackspaceShortensTheAddressToRemember() throws {
		let typist = try typist(words: nil)
		typist.addresses = Addresses([], rules: .init(most: 5, shortest: 1, domains: []))
		type("anne@exemple.frr", typist)
		typist.back()
		type(" ", typist)
		XCTAssertEqual(typist.addresses?.all, ["anne@exemple.fr"])
		field.before = ""
		type("a@", typist)
		typist.back()
		typist.leave()
		XCTAssertEqual(typist.addresses?.all, ["anne@exemple.fr"], "without its @, it is an address no more")
	}

	/// A copied text may become a hotstring, unless it is a code or private.
	func testACopiedTextMakesAHotstring() throws {
		let typist = try typist(words: nil)
		func answers(_ text: String, isPrivate: Bool = false) -> [Typist.Answer] {
			var tip = Tip(label: text, kind: .copied(text), removed: "")
			tip.isPrivate = isPrivate
			return typist.answers(tip)
		}
		XCTAssertEqual(answers("bien à toi"), [.hotstring("bien à toi"), .keep])
		XCTAssertEqual(answers("bien à toi", isPrivate: true), [])
		XCTAssertEqual(answers("482913"), [])
		XCTAssertEqual(typist.answers(Tip(label: "3", kind: .sum, removed: "")), [])
	}

	func testAnAddressNoLongerWantedIsForgotten() throws {
		let typist = try typist(words: Fixtures.words())
		typist.addresses = Addresses(["anne@exemple.fr", "paul@exemple.fr"], rules: .init(most: 5, shortest: 1, domains: []))
		typist.options.isAddress = true
		type("anne", typist)
		let tip = try XCTUnwrap(typist.tips().first)
		XCTAssertEqual(typist.answers(tip), [.forget("anne@exemple.fr"), .hotstring("anne@exemple.fr"), .keep])
		typist.answer(.forget(tip.label), tip)
		XCTAssertEqual(typist.addresses?.all, ["paul@exemple.fr"])
		XCTAssertEqual(typist.tips(), [])
	}

	// ======= Bar =======

	func testTheBarIsEmptyWhereNothingMayBeOffered() throws {
		let typist = try typist(words: Fixtures.words())
		type("Ma regle", typist)
		XCTAssertFalse(typist.tips().isEmpty)
		typist.options.tips = 0
		XCTAssertEqual(typist.tips(), [])
		field.before = "2+2="
		typist.options.takesWords = false
		XCTAssertNil(typist.sum(), "a field of codes takes no sum")
		typist.options.takesWords = true
		XCTAssertEqual(typist.sum()?.label, "4")
	}

	/// Only offered, a correction is a word among the others, and none is there to keep the word typed.
	func testACorrectionThatIsOnlyOfferedIsAWord() throws {
		let typist = try typist(words: Fixtures.words())
		typist.options.correction = .offer
		type("Ma regle", typist)
		let tips = typist.tips()
		XCTAssertEqual(tips.first, Tip(label: "règle", kind: .word, removed: "regle"))
		XCTAssertFalse(tips.contains { $0.kind == .keep })
	}

	func testAWordSentAwayIsOfferedNoMore() throws {
		let words = try Fixtures.words()
		let typist = try typist(words: words)
		field.before = "je suis "
		let tip = try XCTUnwrap(typist.tips().first { $0.kind == .word })
		XCTAssertTrue(typist.answers(tip).contains(.forget(tip.label)))
		XCTAssertEqual(typist.answers(Tip(label: "50", kind: .sum, removed: "")), [], "a sum is no word to forget")
		typist.answer(.keep, tip)
		XCTAssertTrue(typist.tips().contains { $0.label == tip.label }, "and nothing changes until it is asked")
		typist.answer(.forget(tip.label), tip)
		XCTAssertFalse(typist.tips().contains { $0.label == tip.label })
		XCTAssertTrue(words.learned.contains("banned\t\(tip.label.lowercased())"), "for the next time too")
	}

	func testAnEmojiStandsApartFromItsWord() throws {
		let typist = try typist(words: Fixtures.words())
		typist.emojisNamed = { word, _ in word == "chat" ? ["🐱"] : [] }
		XCTAssertFalse(typist.tips().contains { $0.kind == .emoji }, "an empty line names none")
		type("un chat", typist)
		let tip = try XCTUnwrap(typist.tips().first { $0.kind == .emoji })
		typist.take(tip)
		XCTAssertEqual(field.before, "un chat 🐱 ")
		field.before = ""
		typist.moved()
		typist.take(tip)
		XCTAssertEqual(field.before, "🐱 ", "nothing to part it from")
	}

	/// The word a correction wrote is touched later: another word takes its place, and what was typed is not kept.
	func testAnotherWordThanTheOneTypedIsTaken() throws {
		let words = try Fixtures.words()
		let typist = try typist(words: words)
		type("Ma regle ", typist)
		(field.before, field.after) = ("Ma règle", " ")
		typist.moved()
		let tips = typist.tips()
		XCTAssertEqual(tips.first?.label, "« regle »")
		let other = try XCTUnwrap(tips.dropFirst().first)
		typist.take(other)
		XCTAssertEqual(field.before + field.after, "Ma \(other.label) ")
		XCTAssertFalse(words.words.contains("regle"))
	}

	func testTheLettersToComeAreThoseOfTheWords() throws {
		let typist = try typist(words: Fixtures.words())
		type("bonjou", typist)
		let next = typist.nextLetters()
		XCTAssertEqual(next.max { $0.value < $1.value }?.key, "r")
		typist.options.guesses = false
		XCTAssertEqual(typist.nextLetters(), [:])
	}

	// ======= Drawn words =======

	func testADrawnWordTakenBackComesAgain() throws {
		let words = try Fixtures.words(drawn: ["fr"])
		let typist = try typist(words: words)
		let keys = Dictionary(uniqueKeysWithValues: "azertyuiopqsdfghjklmwxcvbn".enumerated().map { i, letter in
			(String(letter), SIMD2(Float(i % 10), Float(i / 10)))
		})
		let trace = "oui".map { keys[String($0)]! }
		XCTAssertTrue(try typist.draw(trace, keys: keys) { $0 })
		let drawn = field.before
		XCTAssertFalse(drawn.isEmpty)
		field.after = " x"
		XCTAssertFalse(typist.tips().contains { $0.kind == .drawn }, "in the middle of a text, the bar goes on")
		field.after = "  "
		XCTAssertTrue(typist.tips().contains { $0.kind == .drawn })
		typist.undo()
		XCTAssertEqual(field.before, "")
		typist.redo()
		XCTAssertEqual(field.before, drawn)
		typist.options.takesWords = false
		XCTAssertFalse(try typist.draw(trace, keys: keys) { $0 })
		XCTAssertEqual(field.before, drawn)
	}

	/// Nothing is erased in a field that is gone.
	func testALineOfAFieldThatIsGoneIsNotErased() throws {
		var gone: Field? = Field()
		let typist = try typist(words: nil, target: gone)
		gone = nil
		typist.eraseLine(toEnd: false)
		typist.undo()
		XCTAssertEqual(field.before, "")
	}

	/// The word typed may be learned from its own offer alone, and to keep things as they are changes nothing.
	func testOnlyTheWordTypedIsLearnedBesideItsCorrection() throws {
		let words = try Fixtures.words()
		let typist = try typist(words: words)
		typist.options.learns = true
		type("Ma reglle ", typist)
		XCTAssertEqual(field.before, "Ma règle ")
		(field.before, field.after) = ("Ma rè", "gle ")
		typist.moved()
		let tips = typist.tips()
		let typed = try XCTUnwrap(tips.first { $0.label == "« reglle »" })
		XCTAssertEqual(typist.answers(typed), [.learn("reglle"), .hotstring("reglle"), .keep])
		for tip in tips where tip != typed { XCTAssertEqual(typist.answers(tip), [], tip.label) }
		XCTAssertEqual(typist.answers(Tip(label: "x", kind: .instead(after: "x"), removed: "x")), [])
		typist.answer(.keep, typed)
		XCTAssertFalse(words.knows("reglle"))
		typist.answer(.learn("reglle"), typed)
		XCTAssertTrue(words.knows("reglle"))
	}
}
