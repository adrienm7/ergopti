// apps/ergoptia/src/ios/tests/unit/KeyboardModelTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class KeyboardModelTests: XCTestCase {
	private let field = Field()

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		change(&settings)
		let typist = Typist(
			layout: try Fixtures.layout(settings.layout), hotstrings: try Fixtures.hotstrings(["french_magickey"]),
			words: try Fixtures.words(), target: field)
		let boards = try JSONDecoder().decode([String: [String]].self, from: Data(Fixtures.text("boards.json").utf8))
		return KeyboardModel(
			settings: settings, typist: typist, boards: try boards.mapValues { try $0.map(Board.Column.init) }, target: field)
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
		let model = try model { $0["auto_capital"] = .flag(false) }
		model.start(.text)
		_ = model.press(try key(model, .shift), time: 1)
		_ = model.press(try key(model, .shift), time: 1.2)
		for letter in ["o", "n"] { _ = model.press(try key(model, letter), time: 2) }
		XCTAssertEqual(field.before, "ON")
		_ = model.press(try key(model, .shift), time: 3)
		_ = model.press(try key(model, "o"), time: 4)
		XCTAssertEqual(field.before, "ONo")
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
		let model = try model()
		let whole = model.board.width
		model.setWide(true)
		let share = (model.board.width - whole) / model.board.width
		XCTAssertEqual(share, 0.3, accuracy: 0.05)
		model.setWide(false)
		XCTAssertEqual(model.board.width, whole)
	}

	/// Near an edge the likely letter wins; at its center a key is always its own.
	func testTheAimFollowsTheLikelyLetterNearAnEdgeOnly() throws {
		let model = try model { $0["aim"] = .number(100) }
		let a = try key(model, "a")
		let next = try XCTUnwrap(model.board.keys.first { $0.y == a.y && abs($0.x - a.x - a.width) < 0.01 })
		let letter = try XCTUnwrap(model.value(next, on: []))
		let edge = a.x + a.width - 0.05
		let middle = a.y + a.height / 2
		XCTAssertEqual(model.key(atX: edge, y: middle, likely: [:])?.code, a.code)
		XCTAssertEqual(model.key(atX: edge, y: middle, likely: [letter: 0.9])?.code, next.code)
		XCTAssertEqual(model.key(atX: a.x + a.width / 2, y: middle, likely: [letter: 1])?.code, a.code)
	}

	func testAKeyChangesTheKeyboardWhenTheSystemShowsNone() throws {
		let model = try model()
		XCTAssertFalse(model.board.keys.contains { $0.kind == .globe })
		model.setNeedsGlobe(true)
		XCTAssertEqual(model.press(try key(model, .globe), time: 0), .nextKeyboard)
	}

	func testMovesByWord() throws {
		let model = try model { $0["row"] = .text("wordleft,space,wordright,back,enter") }
		field.before = "un deux "
		field.after = " trois"
		XCTAssertEqual(model.press(try key(model, .wordLeft), time: 0), .move(-5))
		XCTAssertEqual(model.press(try key(model, .wordRight), time: 0), .move(6))
	}
}
