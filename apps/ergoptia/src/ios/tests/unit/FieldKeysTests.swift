// apps/ergoptia/src/ios/tests/unit/FieldKeysTests.swift

import XCTest

@testable import KeyboardCore

/// The keys that follow the field, the way back to the letters, and what a key gives besides its letter: the cases of
/// FieldKeysTest.java, EnterTest.java and SignsTest.java.
final class FieldKeysTests: XCTestCase {
	private let field = Field()

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel { try Fixtures.model(field, Fixtures.words(), change) }

	private func press(_ text: String, _ model: KeyboardModel) throws {
		_ = model.press(try XCTUnwrap(model.board.keys.first { model.value($0, on: []) == text }, "no key \(text)"), time: 0)
	}

	private func has(_ text: String, _ model: KeyboardModel) -> Bool { model.board.keys.contains { $0.text == text } }

	func testBesideSpace() throws {
		let model = try model()
		model.start(.text)
		XCTAssertFalse(has(".com", model), "a text like another")
		model.start(.address)
		try press("/", model)
		try press(".com", model)
		XCTAssertEqual(field.before, "/.com")
		model.start(.search)
		XCTAssertFalse(has(".com", model), "a search of ours is no address")
		field.before = ""
		model.start(.mail)
		for text in ["m", "o", "i", "@", "a", ".com"] { try press(text, model) }
		XCTAssertEqual(field.before, "moi@a.com")
		let off = try self.model { $0["fieldKeys"] = .flag(false) }
		off.start(.address)
		XCTAssertFalse(has(".com", off))
	}

	/// On every shape no key lies over another, and none but Space moves.
	func testNoOtherKeyMoves() throws {
		for shape in ["compact", "iso", "ansi", "ergodox"] {
			for isWide in [false, true] {
				let model = try model { for id in ["shapeFold", "shapeOpen", "shapeWhole"] { $0[id] = .text(shape) } }
				model.setWide(isWide)
				func places() -> Set<String> {
					Set(model.board.keys.filter { $0.kind != .space }.map { "\($0.kind) \($0.code ?? "") \($0.text ?? "") \($0.x) \($0.y) \($0.width)" })
				}
				model.start(.text)
				let before = places()
				model.start(.address)
				XCTAssertTrue(places().isSuperset(of: before), shape)
				XCTAssertEqual(places().count, before.count + 2, shape)
				let bar = model.board.keys.filter { $0.kind == .space || $0.kind == .text }
				for (i, a) in bar.enumerated() {
					for b in bar.dropFirst(i + 1) {
						let isApart = a.x + a.width <= b.x + 0.01 || b.x + b.width <= a.x + 0.01 || a.y + a.height <= b.y + 0.01
							|| b.y + b.height <= a.y + 0.01
						XCTAssertTrue(isApart, "\(shape): \(a) covers \(b)")
					}
				}
			}
		}
	}

	/// A long press on « .com » opens the other endings; the finger points at the first of them until it slides.
	func testTheOtherEndings() throws {
		let model = try model()
		model.start(.address)
		let end = try XCTUnwrap(model.board.keys.first { $0.text == ".com" })
		var row = try XCTUnwrap(model.choices(end, over: 300, finger: 300, in: 390))
		XCTAssertEqual(row.texts, [".com", ".fr", ".org", ".net", ".eu", ".be", ".ch", ".ca"])
		XCTAssertEqual(row.text, ".fr")
		XCTAssertLessThanOrEqual(row.left + Double(row.texts.count) * HeldChoices.cell, 390)
		XCTAssertTrue(row.follow(300 + HeldChoices.cell))
		XCTAssertEqual(row.text, ".org")
		XCTAssertFalse(row.follow(301 + HeldChoices.cell))
		XCTAssertTrue(row.follow(-500))
		XCTAssertEqual(row.text, ".com")
		XCTAssertEqual(model.choices(end, over: 100, finger: 100, in: 200)?.texts, [".com", ".fr", ".org", ".net"], "those that fit")
		XCTAssertNil(model.choices(Key(kind: .space), over: 100, finger: 100, in: 390))
		model.choose(".fr")
		XCTAssertEqual(field.before, ".fr")
	}

	/// Space and the apostrophe leave the page of signs; another field starts with its letters.
	func testTheLettersComeBackAfterASign() throws {
		let model = try model()
		model.start(.text)
		for end in ["'", " "] {
			model.show(.signs)
			try press("1", model)
			XCTAssertEqual(model.page, .signs, "a digit is seldom alone")
			if end == " " { _ = model.press(Key(kind: .space), time: 0) } else { try press(end, model) }
			XCTAssertEqual(model.page, .letters, end)
		}
		model.show(.signs)
		model.start(.text)
		XCTAssertEqual(model.page, .letters)
		let off = try self.model { $0["lettersBack"] = .flag(false) }
		off.show(.signs)
		_ = off.press(Key(kind: .space), time: 0)
		XCTAssertEqual(off.page, .signs)
	}

	/// Enter says what it does, unless the user does not want it.
	func testEnterSaysWhatItDoes() throws {
		var manners = FieldManners()
		manners.enter = .send
		let model = try model()
		model.start(.text, manners)
		XCTAssertEqual(model.enter, .send)
		XCTAssertEqual(model.enter.name, "Envoyer")
		model.start(.text)
		XCTAssertEqual(model.enter, .line)
		XCTAssertEqual(Set(EnterKey.allCases.map(\.name)).count, EnterKey.allCases.count)
		XCTAssertEqual(Set(EnterKey.allCases.map(\.symbol)).count, EnterKey.allCases.count)
		let off = try self.model { $0["enterSign"] = .flag(false) }
		off.start(.text, manners)
		XCTAssertEqual(off.enter, .line)
	}

	/// Who listens to the keys finds every sign that a long press or a slide opens, each once, and no dead key.
	func testWhatAKeyGivesBesides() throws {
		let model = try model { $0["caps"] = .flag(false) }
		model.start(.text)
		for key in model.board.keys where key.kind == .character {
			let others = model.others(key)
			XCTAssertEqual(Set(others.map(\.text)).count, others.count)
			XCTAssertFalse(others.contains { $0.text == model.value(key) })
			for (text, level) in others {
				XCTAssertEqual(model.value(key, on: level), text)
				XCTAssertNil(Layout.deadKey(text))
			}
		}
		let letter = try XCTUnwrap(model.board.keys.first { model.value($0, on: []) == "e" })
		XCTAssertTrue(model.others(letter).contains { $0.text == "E" && $0.level == .shift })
		XCTAssertEqual(model.others(Key(kind: .space)).count, 0)
		model.start(.address)
		let end = try XCTUnwrap(model.board.keys.first { $0.text == ".com" })
		XCTAssertEqual(model.others(end).map(\.text), [".fr", ".org", ".net", ".eu", ".be", ".ch", ".ca"])
	}
}
