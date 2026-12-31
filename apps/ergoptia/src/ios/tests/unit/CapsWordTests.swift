// apps/ergoptia/src/ios/tests/unit/CapsWordTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// CapsWord, as CapsWordTest of Android holds it, and on the cases of the computers.
final class CapsWordTests: XCTestCase {
	private struct Cases: Decodable {
		struct Written: Decodable {
			let terminators: [String]
			let text: String
			let expected: Bool
		}
		/// In seconds, then in milliseconds.
		struct Pause: Decodable {
			let idle, last, now: Double
			let expected: Bool
		}
		let text: [Written]
		let idle: [Pause]
	}

	private let field = Field()

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let model = try Fixtures.model(field, nil) {
			$0["caps"] = .flag(false)
			change(&$0)
		}
		model.start(.text)
		return model
	}

	private func press(_ model: KeyboardModel, _ kinds: KeyKind..., time: Double = 0) {
		for kind in kinds { _ = model.press(Key(kind: kind), time: time) }
	}

	/// A key that writes one text.
	private func written(_ text: String) -> Key { Key(kind: .text, code: nil, text: text, x: 0, y: 0, width: 1) }

	private func write(_ model: KeyboardModel, _ text: String, time: Double = 0) {
		for sign in text { _ = model.press(sign == " " ? Key(kind: .space) : written(String(sign)), time: time) }
	}

	/// The shipped delimiters and pause are those of the computers until the user changes them there.
	func testEveryCaseOfTheComputers() throws {
		let url = Fixtures.corpus.appendingPathComponent("caps_word/auto_off_vectors.json")
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url))
		let rules = try Fixtures.rules().capsWord
		let texts = cases.text.filter { $0.terminators.count == rules.ends.count - 1 }
		XCTAssertGreaterThan(texts.count, 10)
		for one in texts {
			var word = CapsWord(rules)
			word.toggle(at: 0)
			XCTAssertEqual(word.apply(one.text, at: 1), one.expected ? one.text : Casing.upper(one.text))
			XCTAssertEqual(word.isOn(at: 1), !one.expected, one.text)
		}
		let pauses = cases.idle.filter { $0.idle == rules.idle }
		XCTAssertEqual(pauses.count, 2)
		for pause in pauses {
			var word = CapsWord(rules)
			word.toggle(at: pause.last / 1000)
			XCTAssertEqual(word.isOn(at: pause.now / 1000), !pause.expected, "\(pause)")
		}
	}

	func testShiftThenTheStarWritesTheWordInCapitals() throws {
		let model = try model()
		press(model, .shift, .star)
		XCTAssertEqual(field.before, "", "the star only starts it")
		XCTAssertTrue(model.isCapsWord)
		XCTAssertEqual(model.shift, .off)
		XCTAssertTrue(model.isActive(Key(kind: .shift)), "Shift shows it")
		XCTAssertTrue(model.isActive(Key(kind: .caps)))
		write(model, "abc-d2é")
		XCTAssertEqual(field.before, "ABC-D2É")
		// Backspace leaves the word in capitals.
		press(model, .back)
		write(model, "ê ef")
		XCTAssertEqual(field.before, "ABC-D2Ê ef")
		XCTAssertFalse(model.isCapsWord)
		XCTAssertFalse(model.isActive(Key(kind: .shift)))
	}

	func testEachKeyThatEndsTheWordEndsIt() throws {
		for (kind, text) in [(KeyKind.space, " "), (.enter, "\n"), (.tab, "\t")] {
			field.before = ""
			let model = try model()
			press(model, .shift, .star)
			write(model, "a")
			press(model, kind)
			XCTAssertFalse(model.isCapsWord, "\(kind)")
			write(model, "b")
			XCTAssertEqual(field.before, "A\(text)b")
		}
	}

	func testAPauseEndsIt() throws {
		let model = try model()
		press(model, .shift, .star, time: 100)
		write(model, "a", time: 109)
		write(model, "b", time: 118)
		write(model, "c", time: 128)
		XCTAssertEqual(field.before, "ABc")
		XCTAssertFalse(model.isCapsWord)
	}

	func testTheSecondTimeEndsItAndSoDoesAnotherField() throws {
		let model = try model()
		press(model, .shift, .star, .shift, .star)
		XCTAssertFalse(model.isCapsWord)
		press(model, .shift, .star)
		model.start(.text)
		XCTAssertFalse(model.isCapsWord)
		write(model, "ab")
		XCTAssertEqual(field.before, "ab")
	}

	func testTheSettingTurnsItOff() throws {
		let model = try model { $0["capsWord"] = .flag(false) }
		press(model, .shift, .star)
		XCTAssertFalse(model.isCapsWord)
		XCTAssertEqual(field.before, "★", "the star does what it does without Shift")
	}

	/// The capital of a sentence was not asked for: the star keeps its work.
	func testTheCapitalOfASentenceStartsNothing() throws {
		let model = try model { $0["caps"] = .flag(true) }
		XCTAssertEqual(model.shift, .once)
		press(model, .star)
		XCTAssertFalse(model.isCapsWord)
		XCTAssertEqual(field.before, "★")
	}

	/// Shift held while the star is pressed: the word begins once the finger leaves.
	func testShiftHeldStartsItToo() throws {
		let model = try model { $0["momentary"] = .flag(true) }
		model.hold(.shift)
		press(model, .star)
		XCTAssertTrue(model.release(.shift), "a key was typed meanwhile")
		XCTAssertEqual(model.shift, .off)
		write(model, "ab")
		XCTAssertEqual(field.before, "AB")
	}

	func testADeadKeyWaitsForItsLetter() throws {
		let model = try model()
		press(model, .shift, .star)
		let layout = model.typist.layout
		let levels: [Layout.Level] = [[], .shift, .altgr, [.shift, .altgr]]
		let (dead, level) = try XCTUnwrap(
			model.board.keys.flatMap { key in levels.map { (key, $0) } }
				.first { Layout.deadKey(model.value($0, on: $1)).map { layout.combined("e", after: $0) } == "ê" })
		_ = model.press(dead, on: level, time: 0)
		XCTAssertNotNil(model.typist.deadKey)
		write(model, "e")
		XCTAssertEqual(field.before, "Ê")
	}

	func testASignOfALongPressComesInCapitalsToo() throws {
		let model = try model()
		press(model, .shift, .star)
		model.pick("ê", time: 0)
		XCTAssertEqual(field.before, "Ê")
	}

	/// The star has no key of its own on some layouts: one of theirs writes it.
	func testAKeyOfTheLayoutThatWritesTheStarStartsIt() throws {
		let model = try model()
		press(model, .shift)
		_ = model.press(written("★"), time: 0)
		XCTAssertTrue(model.isCapsWord)
	}
}
