// apps/ergoptia/src/ios/tests/unit/FingersTests.swift

import XCTest

@testable import KeyboardCore

/// What a finger wrote beside the letter it meant: a sign, Shift or Backspace, and the comma. The cases of SentenceTest.java.
final class FingersTests: XCTestCase {
	private let field = Field()
	private var time = 0.0

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let words = try Fixtures.words()
		let model = try Fixtures.model(field, words) {
			$0["caps"] = .flag(false)
			change(&$0)
		}
		model.start(.text)
		words.place(model.neighbours)
		return model
	}

	private func key(_ letter: String, _ model: KeyboardModel) throws -> Key {
		try XCTUnwrap(model.board.keys.first { $0.code != nil && model.typist.layout.value($0.code!, []) == letter }, letter)
	}

	private func tap(_ key: Key, _ model: KeyboardModel, at point: (x: Float, y: Float)? = nil) {
		time += 1
		_ = model.press(key, touch: point ?? (key.x + key.width / 2, key.y + key.height / 2), time: time)
	}

	private func letters(_ text: String, _ model: KeyboardModel) throws {
		for letter in text {
			let kind = letter == " " ? model.board.keys.first { $0.kind == .space } : nil
			tap(try kind ?? key(String(letter), model), model)
		}
	}

	/// Presses a key at its point the nearest to another one.
	private func slip(_ kind: KeyKind, beside other: Key, _ model: KeyboardModel) throws {
		let key = try XCTUnwrap(model.board.keys.first { $0.kind == kind })
		func near(_ aim: Float, _ from: Float, _ size: Float) -> Float { max(from + 0.05, min(aim, from + size - 0.05)) }
		tap(key, model, at: (
			near(other.x + other.width / 2, key.x, key.width), near(other.y + other.height / 2, key.y, key.height)))
	}

	private func typed(_ text: String, _ expected: String, line: UInt = #line) throws {
		field.before = ""
		let model = try model()
		for scalar in text.unicodeScalars { model.typist.type(String(scalar)) }
		XCTAssertEqual(field.before, expected, line: line)
	}

	func testTheSecondWordAfterTellsMore() throws {
		try typed("Quelle et la ", "Quelle et la ")
		try typed("Quelle et la plus ", "Quelle est la plus ")
		try typed("Je paye par carte ", "Je paye par carte ")
	}

	func testASignInThePlaceOfALetterIsThatLetter() throws {
		try typed(";e ", ";e ")
		try typed(";e suis ", "Je suis ")
		try typed(",e suis ", "Je suis ")
		try typed("\u{202F};e suis ", "Je suis ")
		field.before = ""
		let model = try model()
		try letters(",e suis ", model)
		XCTAssertEqual(field.before, "Je suis ")
		model.typist.back()
		XCTAssertEqual(field.before, ",e suis ")
		try letters(",e suis ", model)
		XCTAssertEqual(field.before, ",e suis ,e suis ", "it was given back")
	}

	func testASignThatWasMeantStays() throws {
		for text in ["oui,merci beaucoup ", "la version 3.5 est là ", "un fichier mp3 et du covid19 "] { try typed(text, text) }
	}

	func testALetterInThePlaceOfTheCommaIsTheComma() throws {
		try typed("demainj je viens ", "demain, je viens ")
		try typed("demainj ", "demain, ")
	}

	/// Shift is beside « é » here: a finger that fell on its edge inside a word wanted the letter.
	func testATouchOnShiftIsTheLetterBesideIt() throws {
		let model = try model()
		let aimed = try key("é", model)
		try letters("une pr", model)
		try slip(.shift, beside: aimed, model)
		XCTAssertEqual(model.shift, .once)
		try letters("sentation est ", model)
		XCTAssertEqual(field.before, "une présentation est ")
		// In the middle of the key it was meant.
		field.before = ""
		try letters("une pr", model)
		try letters("", model)
		tap(try XCTUnwrap(model.board.keys.first { $0.kind == .shift }), model)
		try letters("sentation est ", model)
		XCTAssertEqual(field.before, "une prSentation est ")
	}

	/// Backspace took the letter before away where the one beside was meant; twice, the letters had to go.
	func testATouchOnBackspaceIsTheLetterBesideIt() throws {
		var fingers = Fingers()
		func type(_ text: String) { for unit in text.utf16 { fingers.touch(unit, x: 0, y: 0) } }
		type("conne")
		fingers.erase(edge: (3, 2))
		type("ion")
		let fell = fingers.fell(Array("connion".utf16))
		XCTAssertEqual(fell.strays.count, 1)
		XCTAssertEqual(fell.touches?.count, 7)
		type("er")
		fingers.erase(edge: (3, 2))
		fingers.erase(edge: (3, 2))
		XCTAssertEqual(fingers.fell(Array("connion".utf16)).strays.count, 0)
	}

	func testEnterIsLeftAloneWhenTurnedOff() throws {
		for (isOn, expected) in [(true, "j’ai mangé\n"), (false, "j’ai manger\n")] {
			field.before = ""
			let model = try model { $0["correctSend"] = .flag(isOn) }
			for scalar in "j’ai manger".unicodeScalars { model.typist.type(String(scalar)) }
			model.typist.enter()
			XCTAssertEqual(field.before, expected)
		}
	}
}
