// apps/ergoptia/src/ios/tests/unit/KeyboardModelTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class KeyboardModelTests: XCTestCase {
	private let field = Field()

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		try Fixtures.model(field, Fixtures.words(), change)
	}

	private func key(_ model: KeyboardModel, _ letter: String) throws -> Key {
		try XCTUnwrap(model.board.keys.first { model.value($0, on: []) == letter }, "no key \(letter)")
	}

	private func key(_ model: KeyboardModel, _ kind: KeyKind) throws -> Key {
		try XCTUnwrap(model.board.keys.first { $0.kind == kind }, "no key \(kind)")
	}

	func testASentenceStartsWithACapitalThenGoesOn() throws {
		let model = try model()
		model.start(.text)
		for letter in ["o", "u", "i"] { _ = model.press(try key(model, letter), time: 0) }
		XCTAssertEqual(field.before, "Oui")
		for _ in 0..<2 { _ = model.press(try key(model, .space), time: 0) }
		XCTAssertEqual(field.before, "Oui. ")
		XCTAssertEqual(model.shift, .once)
	}

	/// What the hand and the ear are told of what the keys did, once.
	func testWhatHappened() throws {
		let model = try model()
		model.start(.text)
		XCTAssertEqual(model.happenings(), [], "a new field opened its page by itself")
		XCTAssertEqual(model.happening(try key(model, .space)), .space)
		XCTAssertEqual(model.happening(try key(model, "o")), .letter)
		XCTAssertEqual(model.happening(try key(model, .back)), .back)
		XCTAssertEqual(model.happening(try key(model, .shift)), .shift)
		model.typist.options.correction = .auto
		model.typist.hotstrings.add("zz★", "zèbre", [.wordStart, .immediate], priority: Hotstrings.ownPriority)
		func type(_ text: String) { for letter in text { model.typist.type(String(letter)) } }
		type("Ma regle")
		XCTAssertEqual(model.happenings(), [])
		type(" ")
		XCTAssertEqual(model.happenings(), [.correctionMade])
		XCTAssertEqual(model.happenings(), [])
		_ = model.press(try key(model, .back), time: 0)
		XCTAssertEqual(model.happenings(), [.correctionUndone])
		type(" bjr")
		_ = model.happenings()
		_ = model.press(Key(kind: .star), time: 0)
		XCTAssertEqual(model.happenings(), [.hotstringBuiltin])
		type(" zz")
		XCTAssertEqual(model.typist.tips().first { $0.label == "zèbre" }?.happening, .hotstringPersonal)
		_ = model.press(Key(kind: .star), time: 0)
		XCTAssertEqual(model.happenings(), [.hotstringPersonal])
		type("(")
		_ = model.press(Key(kind: .star), time: 0)
		XCTAssertEqual(model.happenings(), [.magicNothing])
		_ = model.press(Key(kind: .page), time: 0)
		XCTAssertEqual(model.happenings(), [.layerChanged])
		model.pick("é")
		XCTAssertTrue(model.happenings().contains(.holdChosen))
	}

	/// Each name is one of the shared file, which says what it gives.
	func testEveryHappeningIsShared() throws {
		let catalog = try FeedbackCatalog(json: Data(Fixtures.text("feedback.json").utf8))
		for happening in Happening.allCases { XCTAssertTrue(catalog.events.contains { $0.id == happening.rawValue }, happening.rawValue) }
	}

	func testTwoQuickPressesKeepShift() throws {
		let model = try model { $0["caps"] = .flag(false) }
		model.start(.text)
		_ = model.press(try key(model, .shift), time: 1)
		_ = model.press(try key(model, .shift), time: 1.2)
		for letter in ["o", "n"] { _ = model.press(try key(model, letter), time: 2) }
		XCTAssertEqual(field.before, "ON")
		_ = model.press(try key(model, .shift), time: 3)
		_ = model.press(try key(model, "o"), time: 4)
		XCTAssertEqual(field.before, "ONo")
	}

	/// Held, a layer lasts until its key is let go; only pressed, it is for one letter as always.
	func testALayerLastsWhileItsKeyIsHeld() throws {
		let model = try model {
			$0["momentary"] = .flag(true)
			$0["caps"] = .flag(false)
		}
		model.start(.text)
		let shift = try key(model, .shift)
		XCTAssertTrue(model.isHeld(shift))
		model.hold(.shift)
		for letter in ["o", "n"] { _ = model.press(try key(model, letter), time: 0) }
		XCTAssertTrue(model.release(.shift))
		_ = model.press(try key(model, "o"), time: 0)
		XCTAssertEqual(field.before, "ONo")
		model.hold(.shift)
		XCTAssertFalse(model.release(.shift))
		_ = model.press(shift, time: 5)
		for letter in ["n", "o"] { _ = model.press(try key(model, letter), time: 6) }
		XCTAssertEqual(field.before, "ONoNo")
	}

	func testAFieldOfNumbersGetsThePad() throws {
		let model = try model()
		model.start(.numbers(sign: ","))
		XCTAssertEqual(model.page, .numbers)
		for digit in ["1", ",", "5"] { _ = model.press(try key(model, digit), time: 0) }
		XCTAssertEqual(field.before, "1,5")
		model.start(.address)
		_ = model.press(try key(model, "a"), time: 0)
		XCTAssertEqual(field.before, "1,5a", "an address starts without a capital")
	}

	func testAWideScreenCutsTheKeyboard() throws {
		let model = try model { $0["center"] = .text("") }
		let whole = model.board.width
		model.setWide(true)
		let share = (model.board.width - whole) / model.board.width
		XCTAssertEqual(share, 0.3, accuracy: 0.05)
		model.setWide(false)
		XCTAssertEqual(model.board.width, whole)
	}

	/// A field that asks for no help, for code or a name of user, keeps what the keys write: Android leaves it alone too.
	func testAFieldThatAsksForNoHelpIsLeftAlone() throws {
		let words = try Fixtures.words(drawn: ["fr"])
		let model = try Fixtures.model(field, words) { $0["caps"] = .flag(false) }
		func write(_ text: String) { for c in text { model.typist.type(String(c)) } }
		model.start(.text)
		write("la maisno ")
		XCTAssertEqual(field.before, "la maison ")
		XCTAssertTrue(model.canDraw)
		field.before = ""
		var manners = FieldManners()
		manners.isCode = true
		model.start(.text, manners)
		XCTAssertFalse(model.canDraw)
		write("la maisno")
		XCTAssertFalse(model.typist.tips().contains { $0.kind == .correction })
		write("  zorblax zorblax zorblax ")
		XCTAssertEqual(field.before, "la maisno  zorblax zorblax zorblax ")
		XCTAssertFalse(words.words.contains("zorblax"), "nothing is learned there")
		field.before = ""
		write("bjr★")
		XCTAssertEqual(field.before, "bonjour", "a hotstring is asked for, and no space follows it")
	}

	/// The star is always meant; the others are left out of a field for code by who asks for it.
	func testHotstringsLeaveCodeWhenAsked() throws {
		for (isOn, written) in [(true, "état;"), (false, "etat;")] {
			let model = try Fixtures.model(field, Fixtures.words(), families: Fixtures.usualFamilies()) { $0["hotCode"] = .flag(isOn) }
			field.before = ""
			var manners = FieldManners()
			manners.isCode = true
			model.start(.text, manners)
			for c in "etat;" { model.typist.type(String(c)) }
			XCTAssertEqual(field.before, written)
			for c in " bjr★" { model.typist.type(String(c)) }
			XCTAssertEqual(field.before, written + " bonjour")
		}
	}

	/// Types a text key by key in an empty field, with French and English written.
	private func typed(_ keys: String, _ change: (inout Settings) -> Void = { _ in }, isCode: Bool = false) throws -> String {
		let model = try Fixtures.model(field, Fixtures.words(offered: ["fr", "en"]), change)
		field.before = ""
		var manners = FieldManners()
		manners.isCode = isCode
		model.start(.text, manners)
		for c in keys { model.typist.type(String(c)) }
		return field.before
	}
	/// « 5 km » stays on one line for who asks for it; a field for code is left alone.
	func testAUnitStaysWithItsNumberWhenAsked() throws {
		let on = { (settings: inout Settings) in settings["unitSpace"] = .flag(true) }
		XCTAssertEqual(try typed("5 km "), "5 km ")
		XCTAssertEqual(try typed("5 km ", on), "5\u{00A0}km ")
		XCTAssertEqual(try typed("20 %", on), "20\u{00A0}%")
		XCTAssertEqual(try typed("5 maisons ", on), "5 maisons ")
		XCTAssertEqual(try typed("20 %", on, isCode: true), "20 %")
	}
	/// In French only, which the sentence tells where two languages are written.
	func testAFrenchSignStaysWithItsWordWhenAsked() throws {
		let on = { (settings: inout Settings) in settings["frenchSpace"] = .flag(true) }
		XCTAssertEqual(try typed("oui !"), "oui !")
		XCTAssertEqual(try typed("oui !", on), "oui\u{202F}!")
		XCTAssertEqual(try typed("« oui »", on), "«\u{00A0}oui\u{00A0}»")
		XCTAssertEqual(try typed("je crois qu’ils savent !", on), "je crois qu’ils savent\u{202F}!")
		XCTAssertEqual(try typed("I think they know !", on), "I think they know !")
		XCTAssertEqual(try typed("j’ai manger !", on), "j’ai mangé\u{202F}!", "the sign still ends its sentence")
		XCTAssertEqual(try typed("oui !", on, isCode: true), "oui !")
	}
	/// Canada leaves « : » and « » » alone, and parts « ! » from nothing.
	func testCanadaPartsFewerSigns() throws {
		for (country, written, own) in [("ca", ["je crois !", "je crois\u{00A0}:"], "je crois!"), ("fr", ["je crois\u{202F}!", "je crois\u{00A0}:"], "je crois !")] {
			let words = try Fixtures.words(offered: ["fr", "en"]) { $0["wordsFrench"] = .text(country) }
			let model = try Fixtures.model(field, words) { $0["frenchSpace"] = .flag(true) }
			for (sign, text) in zip(["!", ":"], written) {
				field.before = "je crois "
				model.start(.text)
				model.typist.type(sign)
				XCTAssertEqual(field.before, text)
			}
			let plain = try Fixtures.model(field, words)
			field.before = "je "
			plain.start(.text)
			plain.typist.take(Tip(label: "crois", kind: .word, removed: ""))
			plain.typist.type("!")
			XCTAssertEqual(field.before, own)
		}
	}
	/// The bar offers the word that two make, for who asks for it, and writes it in their place.
	func testTwoWordsAreOfferedAsOneWhenAsked() throws {
		let words = try Fixtures.words(offered: ["fr", "en"])
		for (text, one) in [
			("mon porte monnaie", "porte-monnaie"), ("Porte monnaie", "Porte-monnaie"), ("some thing", "something"), ("Some thing", "Something"),
			("monnaie", nil), ("", nil), ("porte  monnaie", nil), ("a way", nil), ("l’porte monnaie", nil), ("il mange", nil),
		] as [(String, String?)] {
			XCTAssertEqual(words.whole(text, isHyphened: try Fixtures.rules().isHyphened)?.word, one, text)
		}
		for isOn in [true, false] {
			let model = try model { $0["wordsWhole"] = .flag(isOn) }
			model.start(.text)
			field.before = "leur porte monnaie"
			let tip = model.typist.tips().first { $0.label == "porte-monnaie" }
			XCTAssertEqual(tip != nil, isOn)
			if let tip { model.typist.take(tip) }
			XCTAssertEqual(field.before, isOn ? "leur porte-monnaie " : "leur porte monnaie")
		}
	}
	/// The bar changes the selected text, for who left it so; nothing is offered in a field that asks for no help.
	func testTheBarChangesTheSelectedText() throws {
		func labels(_ selected: String?, isOn: Bool = true, isCode: Bool = false) throws -> (KeyboardModel, [Tip]) {
			let model = try self.model { $0["selected"] = .flag(isOn) }
			field.before = "oui "
			var manners = FieldManners()
			manners.isCode = isCode
			model.start(.text, manners)
			field.selected = selected
			return (model, model.typist.tips().filter { if case .changed = $0.kind { return true } else { return false } })
		}
		XCTAssertEqual(try labels("un  été doux").1.map(\.label), ["Abc", "« »", "Espaces", "é → e"])
		XCTAssertEqual(try labels("Un Été").1.map(\.label), ["ABC", "« »", "é → e"])
		XCTAssertEqual(try labels("«\u{00A0}OUI\u{00A0}»").1.map(\.label), ["abc", "Sans « »"])
		XCTAssertEqual(try labels("123").1.map(\.label), ["« »"])
		for text in [nil, "", " \n"] { XCTAssertEqual(try labels(text).1, []) }
		XCTAssertEqual(try labels(String(repeating: "a", count: 5001)).1, [])
		XCTAssertEqual(try labels("été", isOn: false).1, [])
		XCTAssertEqual(try labels("été", isCode: true).1, [])
		let (model, tips) = try labels("un  été doux")
		model.take(try XCTUnwrap(tips.first { $0.label == "Espaces" }))
		XCTAssertEqual(field.before, "oui un été doux")
		XCTAssertTrue(model.typist.recase(isHeld: false), "Shift goes on with the text just written")
		XCTAssertEqual(field.before, "oui Un Été Doux")
		// Guillemets around nothing go, and only them; without a selection by then, nothing does.
		let (empty, bare) = try labels("« »")
		let without = try XCTUnwrap(bare.first { $0.label == "Sans « »" })
		empty.take(without)
		XCTAssertNil(field.selected)
		XCTAssertEqual(field.before, "oui ")
		empty.take(without)
		XCTAssertEqual(field.before, "oui ")
	}
	/// Nearly a second between two letters: the word is meant, for who asks for it.
	func testAWordSpelledSlowlyIsMeant() throws {
		for (isOn, apart, written) in [(true, 1.0, "maisno "), (false, 1.0, "maison "), (true, 0.2, "maison ")] {
			let model = try model {
				$0["trustSlow"] = .flag(isOn)
				$0["caps"] = .flag(false)
			}
			field.before = ""
			model.start(.text)
			for (i, letter) in "maisno".enumerated() { _ = model.press(try key(model, String(letter)), time: Double(i) * apart) }
			_ = model.press(try key(model, .space), time: 7)
			XCTAssertEqual(field.before, written)
			field.before = ""
			model.start(.text)
			for (i, letter) in "maisno,".enumerated() { _ = model.press(try key(model, String(letter)), time: Double(i) * apart) }
			XCTAssertEqual(field.before, written.replacingOccurrences(of: " ", with: ","))
		}
	}
	/// The item before decides for the next one; the switch off, no sentence starts after « - ».
	func testANewItemOfAListFollowsTheOneBefore() throws {
		struct Case: Decodable {
			let before: String
			let capital: Bool?
		}
		struct Cases: Decodable { let cases: [Case] }
		let file = Fixtures.out.appendingPathComponent("cases/list_vectors.json")
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file)).cases
		XCTAssertGreaterThan(cases.count, 15)
		for isOn in [true, false] {
			let model = try model { $0["listCase"] = .flag(isOn) }
			model.start(.text)
			for item in cases {
				XCTAssertEqual(try Fixtures.rules().isItemCapital(item.before), item.capital, item.before)
				field.before = item.before
				model.capitalize()
				let usual = model.typist.capitals.opens(model.typist.line, isStart: KeyboardModel.startsSentence(item.before))
				XCTAssertEqual(model.shift.isOn, isOn ? item.capital ?? usual : usual, item.before)
			}
		}
	}

	/// What opens and what closes says nothing of a sentence, even when nothing else stands there.
	func testASentenceStartsAcrossItsQuotes() {
		for text in ["", "\"(", "Fini. ", "Fini.) \"", "Fini\n("] { XCTAssertTrue(KeyboardModel.startsSentence(text), text) }
		for text in ["Fini.", "Fini) \"", "\") ", "mot("] { XCTAssertFalse(KeyboardModel.startsSentence(text), text) }
	}

	/// Near an edge the likely letter wins; at its center a key is always its own.
	func testTheAimFollowsTheLikelyLetterNearAnEdgeOnly() throws {
		let model = try model { $0["reach"] = .number(60) }
		let a = try key(model, "a")
		let next = try XCTUnwrap(model.board.keys.first { $0.y == a.y && abs($0.x - a.x - a.width) < 0.01 })
		let letter = try XCTUnwrap(model.value(next, on: []))
		let edge = a.x + a.width - 0.05
		let middle = a.y + a.height / 2
		XCTAssertEqual(model.key(atX: edge, y: middle, likely: [:])?.code, a.code)
		XCTAssertEqual(model.key(atX: edge, y: middle, likely: [letter: 0.9])?.code, next.code)
		XCTAssertEqual(model.key(atX: a.x + a.width / 2, y: middle, likely: [letter: 1])?.code, a.code)
	}

	/// What the maintainer tuned on Android: digits over eleven equal columns, and one key for AltGr.
	func testTheUsualKeyboardIsThatOfAndroid() throws {
		let board = try model().board
		XCTAssertEqual(board.width, 11)
		XCTAssertEqual(board.height, 5)
		let top = board.keys.filter { $0.y == 0 }.sorted { $0.x < $1.x }
		XCTAssertEqual(top.map { $0.text ?? $0.code }, (1...9).map(String.init) + ["0", "Minus"])
		XCTAssertTrue(board.keys.filter { $0.y < 4 }.allSatisfy { $0.width == 1 })
		let last = board.keys.filter { $0.y == 4 }.sorted { $0.x < $1.x }.map(\.kind)
		XCTAssertEqual(last, [.alt, .shift, .star, .space, .back, .word, .enter])
	}

	/// Between the hands stand the keys that erase and move, without those iOS lacks, and none covers another.
	func testAWideScreenHasKeysBetweenTheHands() throws {
		let model = try model()
		model.setWide(true)
		let board = model.board
		let center = board.keys.filter { $0.x > board.width * 0.3 && $0.x + $0.width < board.width * 0.7 && ![.space, .text, .character].contains($0.kind) }
		XCTAssertEqual(
			center.map(\.kind), [.undo, .redo, .left, .up, .down, .right, .wordLeft, .wordRight, .word, .deleteWord, .back, .delete])
		for (i, a) in board.keys.enumerated() {
			for b in board.keys.dropFirst(i + 1) {
				let isApart = a.x + a.width <= b.x + 0.01 || b.x + b.width <= a.x + 0.01 || a.y + a.height <= b.y + 0.01
					|| b.y + b.height <= a.y + 0.01
				XCTAssertTrue(isApart, "\(a) covers \(b)")
			}
		}
	}

	/// The way to the emojis is a key on a wide screen, and a button of the bar on a narrow one: never both.
	func testTheEmojisHaveAKeyOnAWideScreenAlone() throws {
		let model = try model()
		XCTAssertFalse(model.keysHaveEmojis)
		model.setWide(true)
		XCTAssertEqual(model.board.keys.filter { $0.kind == .emoji }.count, 1)
		XCTAssertTrue(model.keysHaveEmojis)
	}

	/// Without the key that erases between them, the last row has it again.
	func testTheLastRowErasesWhenTheCenterDoesNot() throws {
		let model = try model { $0["center"] = .text("") }
		model.setWide(true)
		XCTAssertEqual(model.board.keys.filter { $0.kind == .back }.count, 1)
	}

	func testTheDigitsGoUnderTheLettersWhenAsked() throws {
		let board = try model { $0["digitsBelow"] = .flag(true) }.board
		XCTAssertEqual(Set(board.keys.filter { $0.y == 4 }.compactMap(\.text)), Set((0...9).map(String.init)))
		XCTAssertTrue(board.keys.contains { $0.y == 3 && $0.kind == .space })
	}

	func testAKeyChangesTheKeyboardWhenTheSystemShowsNone() throws {
		let model = try model()
		XCTAssertFalse(model.board.keys.contains { $0.kind == .globe })
		model.setNeedsGlobe(true)
		XCTAssertEqual(model.press(try key(model, .globe), time: 0), .nextKeyboard)
	}

	/// A finger that slides on Backspace removes words, and gives them back when it comes back.
	func testASlideOnBackspaceRemovesWordsAndGivesThemBack() throws {
		let model = try model()
		field.before = "un deux, trois 👍 "
		model.eraseWords(1)
		XCTAssertEqual(field.before, "un deux, trois ")
		model.eraseWords(3)
		XCTAssertEqual(field.before, "un deux")
		model.eraseWords(1)
		XCTAssertEqual(field.before, "un deux, trois ")
		model.eraseWords(9)
		XCTAssertEqual(field.before, "")
		model.eraseWords(0)
		XCTAssertEqual(field.before, "un deux, trois 👍 ")
		model.eraseWords(1)
		model.endErasing()
		model.eraseWords(0)
		XCTAssertEqual(field.before, "un deux, trois ", "once the finger left, nothing comes back")
	}

	func testMovesByWord() throws {
		let model = try model { $0["row"] = .text("wordleft,space,wordright,back,enter") }
		field.before = "un deux "
		field.after = " trois"
		XCTAssertEqual(model.press(try key(model, .wordLeft), time: 0), .move(-5))
		XCTAssertEqual(model.press(try key(model, .wordRight), time: 0), .move(6))
	}
	/// The word after the cursor goes with the space before it, by a key or by a gesture; at the end of the text nothing does.
	func testDeletesTheNextWord() throws {
		let model = try model()
		field.after = " trois quatre"
		XCTAssertEqual(model.press(Key(kind: .deleteWord), time: 0), .deleteWordForward)
		XCTAssertEqual(model.act("deleteword", time: 0), .deleteWordForward)
		XCTAssertEqual(model.nextWord, 6)
		field.after = ""
		XCTAssertEqual(model.nextWord, 0)
	}

	/// The margins of the keys between the hands are a length on the screen, and give way before the keys get too small.
	func testTheKeysBetweenTheHandsHaveMargins() throws {
		let model = try model()
		model.setWide(true)
		let bare = model.board.width
		model.setWidth(1000, centerMargin: 50)
		XCTAssertEqual((model.board.width - bare) / model.board.width * 1000, 100, accuracy: 0.1)
		let undo = try XCTUnwrap(model.board.keys.first { $0.kind == .undo })
		let left = try XCTUnwrap(model.board.keys.filter { $0.y == undo.y && $0.x < undo.x }.map { $0.x + $0.width }.max())
		XCTAssertGreaterThan(Double((undo.x - left) / model.board.width) * 1000, 49.9)
		model.setWidth(Double(bare) * 20, centerMargin: 50)
		XCTAssertEqual(model.board.width, bare, "a narrow screen keeps its keys")
	}

	/// A wide screen has the shape of the narrow one until it has its own.
	func testEachScreenHasItsOwnShape() throws {
		let model = try model {
			$0["digitsFold"] = .flag(false)
			$0["shapeWhole"] = .text("iso")
			$0["split"] = .flag(false)
		}
		func hasDigits() -> Bool { model.board.keys.contains { $0.text == "5" || $0.code == "Digit5" } }
		XCTAssertFalse(hasDigits())
		XCTAssertFalse(model.board.keys.contains { $0.kind == .caps })
		model.setWide(true)
		XCTAssertFalse(hasDigits(), "the wide screen follows")
		XCTAssertTrue(model.board.keys.contains { $0.kind == .caps }, "but for its own format")
		let apart = try self.model {
			$0["digitsFold"] = .flag(false)
			$0["digitsOpen"] = .flag(true)
		}
		apart.setWide(true)
		XCTAssertTrue(apart.board.keys.contains { $0.text == "5" })
	}

	func testAFieldOfNumbersKeepsTheLettersWhenAsked() throws {
		let model = try model { $0["pad"] = .flag(false) }
		model.start(.numbers(sign: nil))
		XCTAssertEqual(model.page, .letters)
	}

	/// What was taken back comes again, until something else is written.
	func testAReplacementTakenBackComesAgain() throws {
		let model = try model()
		for sign in "bjr★".map(String.init) { model.typist.type(sign) }
		let written = field.before
		_ = model.press(Key(kind: .undo), time: 0)
		XCTAssertEqual(field.before, "bjr")
		_ = model.press(Key(kind: .redo), time: 0)
		XCTAssertEqual(field.before, written.trimmingCharacters(in: .whitespaces))
		_ = model.press(Key(kind: .undo), time: 0)
		XCTAssertEqual(field.before, "bjr", "and may be taken back again")
		model.typist.type("s")
		_ = model.press(Key(kind: .redo), time: 0)
		XCTAssertEqual(field.before, "bjrs")
	}

	func testWhatIsReadAloud() {
		XCTAssertEqual(Voice.text(selected: "un", before: "a", after: "b"), "un")
		XCTAssertEqual(Voice.text(selected: "", before: "a ", after: "b"), "a b")
		XCTAssertNil(Voice.text(selected: nil, before: " ", after: "\n"))
		XCTAssertEqual(Voice.rate(0.5), 0.5)
		XCTAssertEqual(Voice.rate(1), 1)
		XCTAssertEqual(Voice.rate(2), 1.2, accuracy: 0.001)
	}

	/// Under Shift, Backspace deletes after the cursor and shows it; the capital of a sentence changes nothing.
	func testTheKeysOfALayerDoSomethingElse() throws {
		let model = try model()
		let back = Key(kind: .back)
		model.capitalize()
		XCTAssertEqual(model.shift, .once)
		XCTAssertEqual(model.shown(back), .back, "the capital came by itself")
		_ = model.press(Key(kind: .shift), time: 0)
		_ = model.press(Key(kind: .shift), time: 5)
		XCTAssertEqual(model.shift, .once)
		XCTAssertEqual(model.shown(back), .delete)
		XCTAssertEqual(model.press(back, time: 6), .deleteForward)
		XCTAssertEqual(model.press(back, time: 7), .deleteForward, "the layer stays until something is written")
		XCTAssertEqual(model.shown(Key(kind: .copy)), .cut)
		XCTAssertEqual(model.shown(Key(kind: .left)), .left, "iOS lets no keyboard select")
		_ = model.press(try key(model, "o"), time: 8)
		XCTAssertEqual(field.before, "O")
		XCTAssertEqual(model.shown(back), .back)
		_ = model.press(Key(kind: .alt), time: 9)
		XCTAssertEqual(model.shown(Key(kind: .left)), .wordLeft)
		_ = model.press(Key(kind: .alt), time: 10)
		_ = model.press(Key(kind: .alt), time: 11)
		_ = model.press(Key(kind: .caps), time: 12)
		XCTAssertEqual(model.shown(back), .back, "a typo in capitals is still removed")
		model.hold(.shift)
		XCTAssertEqual(model.shown(back), .delete)
		_ = model.press(back, time: 13)
		XCTAssertTrue(model.release(.shift), "the key was used, not pressed alone")
	}

	/// Off until asked for; then a word typed in full shows its hotstring until the next key, or until a tap.
	/// How many hotstrings follow one another is a setting, and Backspace gives back what was typed before them all.
	func testHotstringsInAChainStopWhereTheSettingSays() throws {
		for (links, written) in [(1, "zqa "), (2, "zqb "), (3, "zqc ")] {
			field.before = ""
			let model = try model { $0["hotLinks"] = .number(links) }
			for (own, text) in [("zq", "zqa"), ("zqa", "zqb"), ("zqb", "zqc")] { model.typist.hotstrings.add(own, text, [], priority: 0) }
			for letter in "zq " { model.typist.type(String(letter)) }
			XCTAssertEqual(field.before, written)
			model.typist.back()
			XCTAssertEqual(field.before, "zq ")
		}
	}

	func testTheHotstringOfAWordTypedInFull() throws {
		func write(_ text: String, _ model: KeyboardModel) { for letter in text { model.typist.type(String(letter)) } }
		func lessons(_ model: KeyboardModel) -> [String] { model.tips().filter { $0.kind == .lesson }.map(\.label) }
		let usual = try model()
		write("bonjour ", usual)
		XCTAssertEqual(lessons(usual), [])
		field.before = ""
		let model = try model { $0["lessons"] = .flag(true) }
		write("Bonjour ", model)
		let lesson = try XCTUnwrap(model.tips().first)
		XCTAssertEqual(lesson.kind, .lesson, "it comes first")
		XCTAssertTrue(lesson.label.hasSuffix("★ → bonjour  −5"), lesson.label)
		model.take(lesson)
		XCTAssertEqual(field.before, "Bonjour ")
		XCTAssertEqual(lessons(model), [], "a tap only makes it leave")
		for text in ["Bonjour l", "bjr★ ", "bjr★,", "bonjour-"] {
			field.before = ""
			model.typist.moved()
			write(text, model)
			XCTAssertEqual(lessons(model), [], text)
		}
		field.before = ""
		write("bonjour,", model)
		XCTAssertEqual(lessons(model).count, 1)
		model.typist.back()
		XCTAssertEqual(lessons(model), [])
		field.before = ""
		write("bonjour", model)
		model.typist.enter()
		XCTAssertEqual(lessons(model).count, 1, "Enter ends a word too")
		let bare = try self.model { ($0["lessons"], $0["starSpace"]) = (.flag(true), .flag(false)) }
		field.before = ""
		write("bjr★,", bare)
		XCTAssertEqual(field.before, "bonjour,")
		XCTAssertEqual(lessons(bare), [], "a hotstring wrote it")
	}

	func testTheActionsOfGestures() throws {
		let model = try model { $0["gesture_3_tap"] = .text("lock") }
		XCTAssertTrue(model.hasGestures)
		XCTAssertEqual(model.action(.left, fingers: 2), "word")
		XCTAssertNil(model.action(.tap, fingers: 2))
		XCTAssertNil(model.action(.left, fingers: 1))
		(field.before, field.after) = ("un\ndeux trois", " quatre\ncinq")
		XCTAssertEqual(model.act("start", time: 0), .move(-10))
		XCTAssertEqual(model.act("end", time: 0), .move(7))
		XCTAssertEqual(model.act("lastlayout", time: 0), .lastLayout)
		XCTAssertNil(model.act("word", time: 0))
		XCTAssertEqual(field.before, "un\ndeux ")
		XCTAssertNil(model.act("lock", time: 0))
		XCTAssertEqual(model.shift, .locked)
		// Every action a setting offers is done.
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		let offered = try XCTUnwrap(catalog.pages.flatMap(\.rows).first { $0.id == "gesture_2_left" }?.values)
		for case .text(let action) in offered where action != KeyboardModel.nothing { _ = model.act(action, time: 1) }
	}

	/// Fingers that fall together are a gesture once they go the same way, and a fast typing otherwise.
	func testFingersTogetherAreAGestureOrTyping() {
		func fallen(_ delay: Double = 0.03) -> FingerGroup<Int>? {
			var group = FingerGroup<Int>()
			return group.join(2, x: 100, y: 0, at: 1 + delay, first: (1, 0, 0, 1)) ? group : nil
		}
		XCTAssertNil(fallen(0.08), "two letters one after the other")
		var group = fallen()!
		XCTAssertEqual(group.move(1, x: -30, y: 4), .waits)
		XCTAssertEqual(group.move(2, x: 70, y: 0), .gesture(.left))
		XCTAssertTrue(group.isEmpty)
		group = fallen()!
		_ = group.move(1, x: -30, y: 0)
		XCTAssertEqual(group.move(2, x: 130, y: 0), .waits, "apart: no gesture")
		XCTAssertEqual(group.lift(2, at: 1.2) { _ in true }, .waits)
		XCTAssertEqual(group.lift(1, at: 1.22) { _ in true }, .types([1, 2]), "in the order they fell")
		group = fallen()!
		_ = group.lift(1, at: 1.1) { _ in true }
		XCTAssertEqual(group.lift(2, at: 1.15) { $0 == 2 }, .gesture(.tap))
		group = fallen()!
		_ = group.lift(1, at: 1.1) { _ in false }
		XCTAssertEqual(group.lift(2, at: 1.15) { _ in false }, .types([1, 2]), "a tap that does nothing writes")
		group = fallen()!
		XCTAssertTrue(group.join(3, x: 200, y: 0, at: 1.05, first: nil))
		XCTAssertFalse(group.join(4, x: 300, y: 0, at: 1.06, first: nil))
	}

	/// What each kind of key is when it goes down, whatever the keyboard shows.
	func testEveryKindOfKeyHappens() {
		let expected: [(KeyKind, String?, Happening)] = [
			(.enter, nil, .enter), (.star, "★", .magic), (.text, "bonjour", .sign), (.character, "é", .letter), (.character, ",", .sign),
			(.character, nil, .letter), (.character, "", .letter), (.deleteWord, nil, .back), (.page, nil, .shift)
		]
		for (kind, text, happening) in expected { XCTAssertEqual(kind.happening(writing: text), happening, "\(kind) \(text ?? "nil")") }
	}

	/// Another layout is told once, instead of the page that opens with it.
	func testAnotherLayoutHappens() throws {
		let model = try model()
		model.start(.text)
		_ = model.happenings()
		_ = model.press(Key(kind: .page), time: 0)
		model.use(try Fixtures.layout("bepo"))
		XCTAssertEqual(model.happenings(), [.layoutChanged])
		XCTAssertEqual(model.happenings(), [])
	}

	/// What tapping a line of the bar is; what only leads elsewhere is nothing.
	func testWhatATipHappensToBe() {
		let expected: [(Tip.Kind, Happening?)] = [
			(.keep, .correctionUndone), (.instead(after: ""), .correctionUndone), (.correction, .correctionAccepted),
			(.hotstring(left: ""), .hotstringBuiltin), (.copied("a"), .pasted), (.saved("a"), .pasted), (.lesson, nil), (.pad, nil),
			(.word, .completionChosen)
		]
		for (kind, happening) in expected { XCTAssertEqual(Tip(label: "a", kind: kind, removed: "").happening, happening, "\(kind)") }
	}
}
