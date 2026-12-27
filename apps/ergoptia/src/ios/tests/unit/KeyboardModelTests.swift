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
}
