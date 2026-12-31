// apps/ergoptia/src/ios/tests/unit/KeyboardStateTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary
@testable import KeyboardCore

/// The state of the keyboard after each kind of key, page and layer, and what it does without a field.
final class KeyboardStateTests: XCTestCase {
	private let field = Field()

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let model = try Fixtures.model(field, Fixtures.words()) {
			$0["caps"] = .flag(false)
			change(&$0)
		}
		model.start(.text)
		return model
	}

	private func key(_ model: KeyboardModel, _ letter: String) throws -> Key {
		try XCTUnwrap(model.board.keys.first { model.value($0, on: []) == letter }, "no key \(letter)")
	}

	private func press(_ model: KeyboardModel, _ kind: KeyKind, time: Double = 0) -> KeyAction? { model.press(Key(kind: kind), time: time) }

	// ======= Pages =======

	func testAPageOpensAndClosesByTheSameKey() throws {
		let model = try model()
		for (kind, page) in [(KeyKind.page, Page.signs), (.emoji, .emojis), (.clips, .clips), (.layouts, .layouts)] {
			XCTAssertNil(press(model, kind))
			XCTAssertEqual(model.page, page)
			XCTAssertNil(press(model, kind))
			XCTAssertEqual(model.page, .letters)
		}
		_ = press(model, .page)
		XCTAssertTrue(model.board.keys.contains { $0.text == "€" })
		XCTAssertFalse(model.board.keys.contains { $0.kind == .character })
	}

	func testThePadNeedsAFieldOfNumbers() throws {
		let model = try model()
		let before = model.boardVersion
		model.show(.numbers)
		XCTAssertTrue(model.board.keys.contains { $0.code == "KeyA" }, "the letters stay in a field of text")
		XCTAssertEqual(model.boardVersion, before)
	}

	func testAFieldOfNumbersGivesNoBoardOfAnotherKind() throws {
		let model = try model { $0["padOrder"] = .text("calculator") }
		model.start(.numbers(sign: nil))
		XCTAssertEqual(model.board.keys.first { $0.text == "7" }?.y, 0)
	}

	/// A keyboard whose board did not change is not drawn again.
	func testNothingIsPlacedTwice() throws {
		let model = try model()
		model.setWide(true)
		model.setWidth(900, centerMargin: 10)
		model.setNeedsGlobe(true)
		let version = model.boardVersion
		model.setWidth(900, centerMargin: 10)
		model.setNeedsGlobe(true)
		model.setWide(true)
		XCTAssertEqual(model.boardVersion, version)
		model.setWidth(700, centerMargin: 10)
		XCTAssertGreaterThan(model.boardVersion, version)
	}

	func testEachShapeIsDrawn() throws {
		func kinds(_ shape: String) throws -> Set<KeyKind> {
			Set(try model { $0["shapeFold"] = .text(shape) }.board.keys.map(\.kind))
		}
		XCTAssertTrue(try kinds("ansi").isSuperset(of: [.tab, .caps, .shift]))
		XCTAssertTrue(try kinds("iso").isSuperset(of: [.tab, .caps, .shift]))
		XCTAssertFalse(try kinds("compact").contains(.caps))
		let planck = try model { $0["shapeFold"] = .text("planck") }.board
		XCTAssertNotEqual(planck.width, try model().board.width)
		XCTAssertEqual(planck.keys.filter { $0.code == "KeyA" }.count, 1)
	}

	// ======= Layers =======

	func testAnotherLayoutStartsOnItsLetters() throws {
		let model = try model()
		_ = press(model, .alt)
		_ = press(model, .caps)
		_ = press(model, .page)
		model.use(try Fixtures.layout("bepo"))
		XCTAssertEqual(model.page, .letters)
		XCTAssertFalse(model.shift.isOn || model.altgr.isOn)
		_ = model.press(try key(model, "é"), time: 0)
		XCTAssertEqual(field.before, "é")
	}

	func testAltGrIsForOneLetterThenKept() throws {
		let model = try model()
		let less = try key(model, "a")
		let alt = Key(kind: .alt)
		XCTAssertFalse(model.isActive(alt))
		_ = press(model, .alt)
		XCTAssertTrue(model.isActive(alt))
		XCTAssertEqual(model.drawn(less), "<")
		_ = model.press(less, touch: (less.x, less.y), time: 1)
		XCTAssertFalse(model.isActive(alt))
		_ = press(model, .alt)
		_ = press(model, .alt)
		for _ in 0..<2 { _ = model.press(less, time: 2) }
		XCTAssertTrue(model.isActive(alt))
		_ = press(model, .alt)
		XCTAssertFalse(model.isActive(alt))
		XCTAssertEqual(field.before, "<<<")
	}

	func testAltGrLastsWhileItsKeyIsHeld() throws {
		let model = try model { $0["momentary"] = .flag(true) }
		XCTAssertTrue(model.isHeld(Key(kind: .alt)))
		XCTAssertFalse(model.isHeld(Key(kind: .space)))
		model.hold(.alt)
		let letter = try key(model, "a")
		for _ in 0..<2 { _ = model.press(letter, time: 0) }
		XCTAssertFalse(model.release(.shift), "another key was let go")
		XCTAssertTrue(model.isActive(Key(kind: .alt)))
		XCTAssertTrue(model.release(.alt))
		XCTAssertFalse(model.isActive(Key(kind: .alt)))
		_ = model.press(letter, time: 0)
		XCTAssertEqual(field.before, "<<a")
		XCTAssertFalse(model.release(.alt), "it is held no more")
	}

	func testTheKeysOfALayerShowThatItIsOpen() throws {
		let model = try model()
		let (shift, caps) = (Key(kind: .shift), Key(kind: .caps))
		XCTAssertFalse(model.isActive(shift) || model.isActive(caps))
		_ = press(model, .shift)
		XCTAssertTrue(model.isActive(shift))
		XCTAssertFalse(model.isActive(caps), "for one letter")
		_ = press(model, .caps)
		XCTAssertTrue(model.isActive(shift) && model.isActive(caps))
		XCTAssertFalse(model.isActive(try key(model, "a")))
	}

	func testShiftChangesTheCaseOfWhatIsSelected() throws {
		let model = try model()
		field.selected = "bonjour"
		XCTAssertNil(press(model, .shift))
		XCTAssertEqual(field.before, "Bonjour")
		XCTAssertEqual(model.shift, .off, "it had nothing more to do")
	}

	func testShiftHeldChangesTheWordAtTheCursor() throws {
		let model = try model()
		(field.before, field.after) = ("oui bon", "jour non")
		XCTAssertTrue(model.holdShift())
		XCTAssertEqual(field.before + "|" + field.after, "oui Bon|jour non")
		(field.before, field.after) = ("oui ", "")
		XCTAssertFalse(model.holdShift(), "no word there")
		_ = press(model, .caps)
		field.before = "bon"
		XCTAssertFalse(model.holdShift(), "the capitals are on")
	}

	// ======= Keys =======

	func testAKeyWithNothingOnALayerWritesNothingAndLeavesItOpen() throws {
		let json = #"{"name":"x","rows":{"KeyA":["a",null,null,null],"KeyB":["b",null,"ß",null]},"dead":{}}"#
		let model = try model()
		model.use(try Layout(id: "x", json: Data(json.utf8)))
		_ = press(model, .alt)
		XCTAssertNil(model.press(try key(model, "a"), time: 0))
		XCTAssertEqual(field.before, "")
		XCTAssertTrue(model.isActive(Key(kind: .alt)))
		_ = press(model, .space)
		XCTAssertEqual(field.before, " ", "this layout says nothing of Space")
	}

	func testWhatTheScreenHasLeftToDo() throws {
		let model = try model()
		(field.before, field.after) = ("un deux", " trois")
		let expected: [(KeyKind, KeyAction)] = [
			(.up, .moveLine(-1)), (.down, .moveLine(1)), (.left, .move(-1)), (.right, .move(1)), (.wordLeft, .move(-4)), (.wordRight, .move(6)),
			(.speak, .speak), (.globe, .nextKeyboard), (.hide, .hide), (.settings, .settings), (.stand, .stand), (.copy, .copy),
			(.cut, .cut), (.paste, .paste), (.delete, .deleteForward), (.deleteWord, .deleteWordForward)
		]
		for (kind, action) in expected { XCTAssertEqual(press(model, kind), action, "\(kind)") }
		XCTAssertEqual(model.nextWord, 6)
		XCTAssertEqual(field.before, "un deux", "nothing was written meanwhile")
	}

	func testTheStarAndTabWrite() throws {
		let model = try model()
		field.before = "bjr"
		_ = press(model, .star)
		XCTAssertEqual(field.before, "bonjour ")
		_ = press(model, .tab)
		XCTAssertEqual(field.before.last, "\t")
	}

	/// The application may let its field go while a finger is still down.
	func testWithoutAFieldNothingMoves() throws {
		var words = Optional(Field())
		words?.before = "un deux"
		let model = try Fixtures.model(words!, Fixtures.words())
		model.start(.text)
		words = nil
		XCTAssertEqual(model.act("start", time: 0), .move(0))
		XCTAssertEqual(model.act("end", time: 0), .move(0))
		XCTAssertEqual(press(model, .wordLeft), .move(0))
		XCTAssertEqual(press(model, .wordRight), .move(0))
		XCTAssertEqual(model.nextWord, 0)
		XCTAssertFalse(model.isInWord)
		model.write("x")
		model.capitalize()
		XCTAssertEqual(model.shift, .once, "an empty text starts with a capital")
	}

	func testWhatIsDrawnOnAKey() throws {
		let model = try model()
		XCTAssertNil(model.drawn(Key(kind: .space)))
		XCTAssertEqual(model.drawn(try key(model, "a"), on: .shift), "A")
		var own = Key(kind: .text, code: nil, text: "bonjour", x: 0, y: 0, width: 1)
		XCTAssertEqual(model.drawn(own), "bonjour")
		XCTAssertFalse(model.isDead(own))
		own.label = "bjr"
		XCTAssertEqual(model.drawn(own), "bjr")
	}

	func testADeadKeyIsToldFromTheOthers() throws {
		let model = try model()
		model.use(try Fixtures.layout("azerty"))
		let dead = try XCTUnwrap(model.board.keys.first { Layout.deadKey(model.value($0)) != nil } ?? Board.compact(model.typist.layout, {
			var shape = Board.Shape()
			shape.last = .show
			return shape
		}()).keys.first { Layout.deadKey(model.value($0)) != nil })
		XCTAssertTrue(model.isDead(dead))
		XCTAssertFalse(model.isDead(try key(model, "a")))
		XCTAssertFalse(model.isDead(Key(kind: .space)))
	}

	func testATextOfAPageIsWrittenAsItIs() throws {
		let model = try model()
		field.before = "un "
		model.write("regle bjr★")
		XCTAssertEqual(field.before, "un regle bjr★")
	}

	func testAChoiceOverTheKeysIsNoted() throws {
		let model = try model()
		var choices = Settings.Choices()
		model.choose(.flag(true), for: "capitals", in: &choices)
		XCTAssertTrue(model.settings.flag("capitals"))
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		settings.follow(choices)
		XCTAssertTrue(settings.flag("capitals"))
	}

	/// The signs put around a selection: each group is chosen, and none when the whole is off.
	func testASelectionIsWrappedByTheGroupsChosen() throws {
		func wrapped(_ change: (inout Settings) -> Void) throws -> String {
			(field.before, field.selected) = ("", "mot")
			var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
			for group in ["", "_delimiters"] { settings["wrap" + group] = .flag(true) }
			change(&settings)
			let typist = Typist(
				layout: try Fixtures.layout("ergopti"), hotstrings: Hotstrings(), spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: nil,
				wraps: try Wraps(json: Data(Fixtures.text("wraps.json").utf8)), target: field)
			let model = try KeyboardModel(settings: settings, typist: typist, boards: [:], target: field)
			model.start(.text)
			typist.type("(")
			return field.before
		}
		XCTAssertEqual(try wrapped { _ in }, "(mot)")
		XCTAssertEqual(try wrapped { $0["wrap_delimiters"] = .flag(false) }, "(")
		XCTAssertEqual(try wrapped { $0["wrap"] = .flag(false) }, "(")
	}

	// ======= Aim and drawing =======

	func testATouchFarFromEveryKeyIsForNone() throws {
		let model = try model()
		XCTAssertNil(model.key(atX: -5, y: -5, likely: [:]))
		XCTAssertNotNil(model.key(atX: -0.5, y: 0.5, likely: [:]), "a little beside is still for it")
	}

	/// A sign after its space, a dead key and a letter say nothing of what a finger missed on another key.
	func testTheSignsBesideTheLetters() throws {
		let model = try model()
		for id in ["ergopti", "azerty", "bepo"] {
			model.use(try Fixtures.layout(id))
			let neighbours = model.neighbours
			XCTAssertGreaterThan(neighbours.count, 26, id)
			XCTAssertTrue(neighbours.contains { $0.letter == " ".utf16.first }, id)
		}
	}

	/// Shift may be a dead key where the letter is none: a finger that misses it wrote no sign.
	func testADeadKeyIsNoSignBeside() throws {
		let model = try model()
		let json = #"{"name":"x","rows":{"KeyA":["a","\u0001^",null,null],"KeyB":["b"," ;",null,null]},"dead":{}}"#
		model.use(try Layout(id: "x", json: Data(json.utf8)))
		XCTAssertNotNil(Layout.deadKey(model.typist.layout.value("KeyA", .shift)))
		func others(_ letter: String) -> Units? { model.neighbours.first { $0.letter == letter.utf16.first }?.others }
		XCTAssertEqual(others("a"), [])
		XCTAssertEqual(others("b"), Units(";".utf16))
	}

	/// A finger that missed a letter for the digit beside it: the word is written right at its space, and Backspace gives
	/// back what was typed.
	func testASignInAWordIsTheLetterBeside() throws {
		let words = try Fixtures.words()
		let model = try Fixtures.model(field, words) { $0["correct"] = .text("auto") }
		model.use(try Fixtures.layout("azerty"))
		model.start(.text)
		words.place(model.neighbours)
		field.before = "oui "
		for sign in "bon,our" { model.typist.type(String(sign)) }
		model.typist.type(" ")
		XCTAssertEqual(field.before, "oui bonjour ")
		model.typist.back()
		XCTAssertEqual(field.before, "oui bon,our ")
	}

	/// Shift gives a word drawn over the keys its capitals: one, then all.
	func testAWordDrawnHasTheCapitalsAskedFor() throws {
		func drawn(_ layers: [KeyKind]) throws -> String {
			field.before = ""
			let model = try Fixtures.model(field, Fixtures.words(drawn: ["fr"])) { $0["caps"] = .flag(false) }
			model.start(.text)
			for (i, kind) in layers.enumerated() { _ = press(model, kind, time: Double(i) * 5) }
			let trace = try "bonjour".map { letter in
				let key = try key(model, String(letter))
				return (x: key.x + key.width / 2, y: key.y + key.height / 2)
			}
			var path: [(x: Float, y: Float)] = []
			for (a, b) in zip(trace, trace.dropFirst()) {
				for i in 0..<10 { path.append((a.x + (b.x - a.x) * Float(i) / 10, a.y + (b.y - a.y) * Float(i) / 10)) }
			}
			path.append(trace.last!)
			XCTAssertTrue(try model.draw(path, ratio: 1.3))
			return field.before
		}
		let word = try drawn([])
		XCTAssertEqual(word, "bonjour")
		XCTAssertEqual(try drawn([.shift]), "Bonjour")
		XCTAssertEqual(try drawn([.caps]), "BONJOUR")
	}
}
