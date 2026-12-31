// apps/ergoptia/src/ios/tests/unit/TypistTests.swift

import XCTest

@testable import KeyboardCore

final class TypistTests: XCTestCase {
	private let field = Field()

	private func typist(_ layout: String = "ergopti", learned: String = "") throws -> Typist {
		Typist(
			layout: try Fixtures.layout(layout), hotstrings: try Fixtures.hotstrings(Fixtures.usualFamilies()),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: try Fixtures.words(learned: learned), target: field)
	}

	private func type(_ text: String, _ typist: Typist) { for c in text { typist.type(String(c)) } }

	func testAHotstringIsWrittenAndTakenBack() throws {
		let typist = try typist()
		type("bjr★", typist)
		XCTAssertEqual(field.before, "bonjour ")
		for left in ["bonjour", "bjr", "bj"] {
			typist.back()
			XCTAssertEqual(field.before, left, "the space, then the hotstring, then one character")
		}
	}

	func testAWordIsCorrectedThenKeptOnceTakenBack() throws {
		let typist = try typist()
		type("Ma regle ", typist)
		XCTAssertEqual(field.before, "Ma règle ")
		typist.back()
		XCTAssertEqual(field.before, "Ma regle ")
		typist.back()
		type(" ", typist)
		XCTAssertEqual(field.before, "Ma regle ", "a word given back is not corrected again")
	}

	/// A word given back is not written by the correction, nor by a hotstring that only gives it its accents.
	func testAWordGivenBackIsNotExpandedAgain() throws {
		let hotstrings = Hotstrings()
		hotstrings.add("regle", "règle", [], priority: 0)
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: hotstrings, spaces: try Fixtures.spaces(), rules: try Fixtures.rules(),
			words: try Fixtures.words(learned: ""), target: field)
		type("ma regle ", typist)
		XCTAssertEqual(field.before, "ma règle ")
		typist.back()
		typist.back()
		type(" ", typist)
		XCTAssertEqual(field.before, "ma regle ")
		typist.startField()
		field.before = ""
		type("ma regle ", typist)
		XCTAssertEqual(field.before, "ma règle ", "another field starts anew")
	}

	/// The next word tells more of the one before, which Space then judges again; one Backspace gives back both.
	func testTheNextWordCorrectsTheOneBefore() throws {
		let typist = try typist()
		type("je pense que sa va ", typist)
		XCTAssertEqual(field.before, "je pense que ça va ")
		typist.back()
		XCTAssertEqual(field.before, "je pense que sa va ")
		typist.back()
		type(" ", typist)
		XCTAssertEqual(field.before, "je pense que sa va ", "a word given back is not corrected again")
	}

	/// The words around choose the accents: « la » stays, since both exist and nothing follows it yet.
	func testAccentsComeBackWhereTheWordsAroundAskThem() throws {
		let typist = try typist()
		type("il etait la ", typist)
		XCTAssertEqual(field.before, "il était la ")
	}

	func testTheBarOffersTheResultOfASum() throws {
		let typist = try typist()
		typist.options.decimalSeparator = ","
		field.before = "Il reste 12,5*4="
		let tip = try XCTUnwrap(typist.tips().first)
		XCTAssertEqual(tip.kind, .sum)
		typist.take(tip)
		XCTAssertEqual(field.before, "Il reste 12,5*4=50", "nothing follows a result")
		field.before = "2*23="
		XCTAssertEqual(typist.sum()?.label, "46")
		typist.options.sums = false
		XCTAssertNil(typist.sum())
		XCTAssertFalse(typist.tips().contains { $0.kind == .sum })
	}

	func testTheStarTellsWhenItWouldWrite() throws {
		let typist = try typist()
		type("bj", typist)
		XCTAssertFalse(typist.isStarReady)
		type("r", typist)
		XCTAssertTrue(typist.isStarReady)
	}

	func testNothingIsReplacedWhereTheFieldTakesNoWords() throws {
		let typist = try typist()
		typist.options.takesWords = false
		type("bjr★ regle  ", typist)
		XCTAssertEqual(field.before, "bjr★ regle  ")
		XCTAssertTrue(typist.tips().isEmpty)
	}

	func testADeadKeyWaitsForItsLetter() throws {
		let typist = try typist("azerty")
		let circumflex = try XCTUnwrap(typist.layout.value("BracketLeft", []))
		XCTAssertNotNil(Layout.deadKey(circumflex))
		typist.type(circumflex)
		XCTAssertEqual(field.before, "")
		XCTAssertNotNil(typist.deadKey)
		typist.type("e")
		XCTAssertEqual(field.before, "ê")
		XCTAssertNil(typist.deadKey)
	}

	func testTwoSpacesMakeAPointAndTheStarRepeats() throws {
		let typist = try typist()
		type("Oui  a", typist)
		XCTAssertEqual(field.before, "Oui. a")
		field.before = "al"
		typist.moved()
		typist.type("★")
		XCTAssertEqual(field.before, "all")
	}

	func testBackspaceRemovesAWholeEmoji() throws {
		let typist = try typist()
		field.before = "a👨‍👩‍👧"
		typist.back()
		XCTAssertEqual(field.before, "a")
	}

	/// A web page, or the start of a paragraph in some applications, shows nothing before the cursor: the key did nothing.
	func testBackspaceErasesWhereTheApplicationShowsNothing() throws {
		let hidden = Hidden(isShown: false)
		let typist = try Fixtures.model(hidden, nil).typist
		hidden.text = "abc"
		typist.back()
		XCTAssertEqual(hidden.text, "ab")
		typist.backWord()
		XCTAssertEqual(hidden.text, "a", "a word cannot be told: one letter goes")
	}

	func testAWordIsRemovedWithTheSpacesAfterIt() throws {
		let typist = try typist()
		field.before = "un été  "
		typist.backWord()
		XCTAssertEqual(field.before, "un ")
	}

	func testTheBarOffersTheCorrectionFirst() throws {
		let typist = try typist()
		type("Ma regle", typist)
		let tips = typist.tips()
		XCTAssertEqual(tips.first?.label, "règle")
		XCTAssertEqual(tips.first?.kind, .correction)
		XCTAssertEqual(tips.first?.writer, .space, "the bar shows the key that writes it")
		typist.take(tips[1])
		type(" ", typist)
		XCTAssertEqual(field.before, "Ma regle ", "the word was kept from the bar")
	}

	func testTheBarOffersAHotstringWithItsRest() throws {
		let typist = try typist()
		type("bjr", typist)
		let tip = try XCTUnwrap(typist.tips().first { $0.label == "bonjour" })
		XCTAssertEqual(tip.kind, .hotstring(left: "★"))
		XCTAssertEqual(tip.writer, .star)
		typist.take(tip)
		XCTAssertEqual(field.before, "bonjour ")
	}

	func testTheCursorPutBackInAWordOffersOthers() throws {
		let typist = try typist()
		(field.before, field.after) = ("la mai", "son est")
		typist.moved()
		let tip = try XCTUnwrap(typist.tips().first)
		XCTAssertNotEqual(tip.label, "maison")
		typist.take(tip)
		XCTAssertEqual(field.before, "la \(tip.label)")
		XCTAssertEqual(field.after, " est")
	}

	func testACorrectionTouchedLaterGivesBackWhatWasTyped() throws {
		let typist = try typist()
		type("Ma regle ", typist)
		(field.before, field.after) = ("Ma règle", " ")
		typist.moved()
		let tips = typist.tips()
		XCTAssertEqual(tips.first?.label, "« regle »")
		// Held, what was typed may be learned; another word is known, and what nothing corrected was typed so.
		XCTAssertEqual(typist.answers(tips[0]), [.learn("regle"), .keep])
		XCTAssertEqual(typist.answers(tips[1]), [])
		XCTAssertEqual(typist.answers(Tip(label: "maison", kind: .instead(after: "son"), removed: "mai")), [])
		typist.take(tips[0])
		XCTAssertEqual(field.before + field.after, "Ma regle ")
	}

	func testAWordOffersTheEmojiItNames() throws {
		let typist = try typist()
		let emojis = try Emojis(list: Fixtures.text("emoji-list.txt"), words: Data(Fixtures.text("emoji-words.txt").utf8))
		let first = emojis.groups[0].emojis[0].id
		XCTAssertEqual(emojis.keeping { $0 == first }.groups.map { $0.emojis.map(\.id) }, [[first]])
		typist.emojisNamed = { emojis.named($0, uses: [:], max: $1) }
		type("un chat ", typist)
		let tip = try XCTUnwrap(typist.tips().first { $0.kind == .emoji }, "\(typist.tips())")
		typist.take(tip)
		XCTAssertEqual(field.before, "un chat \(tip.label) ")
		XCTAssertTrue(emojis.named("tres", uses: [:], max: 2).isEmpty)
	}

	func testWhatIsTypedIsLearnedAndKept() throws {
		let first = try typist()
		type("Bonjour ergoptix, ergoptix.", first)
		let words = try Fixtures.words()
		for _ in 0..<2 { words.learn("Bonjour ergoptix") }
		XCTAssertEqual(words.words, ["ergoptix"])
		field.before = ""
		let second = try typist(learned: words.learned)
		type("ergop", second)
		XCTAssertTrue(second.tips().contains { $0.label == "ergoptix" })
	}

	/// The star or Space ends the word with one the user types often, when they chose so; Backspace gives it back.
	func testAKeyTakesTheFirstLearnedWord() throws {
		let words = try Fixtures.words()
		for _ in 0..<3 { words.learn("je vois zorblax") }
		let learned = words.learned
		func written(_ text: String, _ taker: Typist.Options.Taker, isQuiet: Bool = false) throws -> Typist {
			let typist = try self.typist(learned: learned)
			typist.options.taker = taker
			typist.options.isQuiet = isQuiet
			field.before = ""
			type(text, typist)
			return typist
		}
		_ = try written("zor★", .tap)
		XCTAssertEqual(field.before, "zorr", "the star repeats the letter")
		let typist = try written("Zor★", .star)
		XCTAssertEqual(field.before, "Zorblax")
		typist.back()
		XCTAssertEqual(field.before, "Zor")
		_ = try written("zor vert ", .space)
		XCTAssertEqual(field.before, "zorblax vert ", "a whole word is left alone")
		_ = try written("bjr★", .star)
		XCTAssertEqual(field.before, "bonjour ", "a hotstring comes first")
		_ = try written("zor ", .space, isQuiet: true)
		XCTAssertEqual(field.before, "zor ", "nothing changes by itself in an address")
		_ = try written("zor★", .star, isQuiet: true)
		XCTAssertEqual(field.before, "zorblax", "the star is asked for")
	}

	/// The text left alone, Space writes no other word than the one typed; the star is always meant.
	func testTheStarAloneTakesAWordInATextLeftAlone() throws {
		let words = try Fixtures.words()
		for _ in 0..<3 { words.learn("je vois zorblax") }
		for (taker, key, written) in [(Typist.Options.Taker.space, " ", "zor "), (.star, "★", "zorblax")] {
			let typist = try typist(learned: words.learned)
			typist.options.taker = taker
			typist.options.isQuiet = true
			field.before = ""
			type("zor", typist)
			XCTAssertEqual(typist.tips().contains { $0.writer == taker }, taker == .star)
			type(key, typist)
			XCTAssertEqual(field.before, written)
		}
	}

	/// The star writes the hotstring and not the word learned: the bar says so.
	func testTheBarNamesTheHotstringOfTheStarAlone() throws {
		let words = try Fixtures.words()
		for _ in 0..<3 { words.learn("je vois bjrolax") }
		let typist = try typist(learned: words.learned)
		typist.options.taker = .star
		type("bjr", typist)
		let tips = typist.tips()
		XCTAssertTrue(tips.contains { $0.label == "bjrolax" && $0.writer == nil })
		XCTAssertEqual(tips.filter { $0.writer == .star }.map(\.label), ["bonjour"])
		type("★", typist)
		XCTAssertEqual(field.before, "bonjour ")
	}

	/// The bar shows which key would write the learned word, with what it adds to the letters typed.
	func testTheBarShowsWhatTheKeyWouldAdd() throws {
		let words = try Fixtures.words()
		for _ in 0..<3 { words.learn("je vois zorblax") }
		for _ in 0..<3 { words.learn("je vois étagerbo") }
		for _ in 0..<3 { words.learn("je vois bjrolax") }
		let learned = words.learned
		func offers(_ text: String, _ taker: Typist.Options.Taker) throws -> (typist: Typist, tips: [Tip]) {
			let typist = try self.typist(learned: learned)
			typist.options.taker = taker
			field.before = text
			return (typist, typist.tips())
		}
		for taker in [Typist.Options.Taker.star, .space] {
			let (typist, tips) = try offers("Zor", taker)
			let first = try XCTUnwrap(tips.first)
			XCTAssertEqual(first.label, "Zorblax")
			XCTAssertEqual(first.writer, taker)
			XCTAssertEqual([first.parts.typed, first.parts.left], ["Zor", "blax"])
			XCTAssertEqual(tips.filter { $0.writer == taker }.count, 1, "one key writes one offer")
			typist.type(try XCTUnwrap(taker.key))
			XCTAssertEqual(field.before.trimmingCharacters(in: .whitespaces), first.label, "the key does what the bar says")
		}
		let tapped = try offers("Zor", .tap).tips
		XCTAssertTrue(tapped.contains { $0.label == "Zorblax" && $0.writer == nil && $0.parts.left.isEmpty })
		let bare = try XCTUnwrap(offers("etager", .star).tips.first)
		XCTAssertEqual([bare.parts.typed, bare.parts.left], ["étager", "bo"], "the accents come with the word")
		let hotstring = try XCTUnwrap(offers("bjr", .star).tips.first)
		XCTAssertEqual(hotstring.kind, .hotstring(left: Hotstrings.magic), "a hotstring comes first")
		XCTAssertEqual(hotstring.writer, .star)
		// A learned word that the letters of a hotstring begin leaves the star to it.
		for _ in 0..<3 { words.learn("je vois bjrette") }
		let both = try self.typist(learned: words.learned)
		both.options.taker = .star
		field.before = "bjr"
		XCTAssertEqual(both.tips().filter { $0.writer == .star }.map(\.label), ["bonjour"])
		both.type(Hotstrings.magic)
		XCTAssertEqual(field.before, "bonjour ")
		let corrected = try XCTUnwrap(offers("bonjuor", .tap).tips.first { $0.kind == .correction })
		XCTAssertEqual(corrected.writer, .space)
		// In the calm the user asked for, Space writes a space; the star, struck on purpose, still takes the word.
		for (taker, written) in [(Typist.Options.Taker.space, "zor "), (.star, "zorblax")] {
			let calm = try self.typist(learned: learned)
			calm.options.taker = taker
			calm.options.isQuiet = true
			field.before = "zor"
			calm.type(try XCTUnwrap(taker.key))
			XCTAssertEqual(field.before, written)
		}
		XCTAssertFalse(try offers("vert", .space).tips.contains { $0.writer == .space }, "Space leaves a whole word alone")
	}

	func testTheNextWordIsOfferedUnlessTurnedOff() throws {
		let typist = try typist()
		field.before = "je suis "
		XCTAssertTrue(typist.tips().contains { $0.kind == .word })
		typist.options.offersNext = false
		XCTAssertFalse(typist.tips().contains { $0.kind == .word })
		field.before = "je sui"
		XCTAssertTrue(typist.tips().contains { $0.kind == .word }, "the end of a word is still offered")
	}
}
