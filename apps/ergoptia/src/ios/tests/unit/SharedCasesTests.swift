// apps/ergoptia/src/ios/tests/unit/SharedCasesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The cases that every phone keyboard answers (tests/android/unit of the touch-keyboard package).
final class SharedCasesTests: XCTestCase {
	private func cases(_ name: String) throws -> Data {
		try Data(contentsOf: Fixtures.out.appendingPathComponent("cases").appendingPathComponent("\(name).json"))
	}

	private func typist(_ field: Field, _ hotstrings: Hotstrings = Hotstrings(), wraps: Wraps = Wraps()) throws -> Typist {
		Typist(layout: try Fixtures.layout("ergopti"), hotstrings: hotstrings, spaces: try Fixtures.spaces(), words: nil, wraps: wraps, target: field)
	}

	private struct Wrapped: Decodable {
		struct Case: Decodable {
			let typed, from: String
			let to: String?
			let on: [String]?
		}

		let cases: [Case]
	}

	/// The text is the one of Android; the selection is not kept, which iOS allows no keyboard.
	func testASignGoesAroundTheSelection() throws {
		let all = try JSONDecoder().decode(Wrapped.self, from: cases("wrap_vectors")).cases
		XCTAssertGreaterThan(all.count, 30)
		let wraps = try Wraps(json: Data(Fixtures.text("wraps.json").utf8))
		let settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		let usual = wraps.groups.filter { settings.flag("wrap_\($0)") }
		XCTAssertFalse(usual.isEmpty)
		for item in all {
			let parts = item.from.components(separatedBy: "¦")
			let field = Field()
			(field.before, field.selected, field.after) = (parts[0], parts[1], parts[2])
			let typist = try typist(field, wraps: wraps)
			typist.options.wraps = item.on.map(Set.init) ?? usual
			typist.type(item.typed)
			let expected = item.to?.replacingOccurrences(of: "¦", with: "") ?? parts[0] + item.typed + parts[2]
			XCTAssertEqual(field.before + field.after, expected, "\(item.typed) over \(item.from)")
		}
	}

	private struct Held: Decodable {
		struct Case: Decodable {
			let offered, word: String
			let learns: Bool
			let again: Bool?
			let answers: [String]
		}

		let cases: [Case]
	}

	private static func name(_ answer: Typist.Answer) -> String {
		switch answer {
		case .learn: "learn"
		case .forget: "forget"
		case .keep: "keep"
		}
	}

	func testAHeldWordIsLearnedOrForgotten() throws {
		let all = try JSONDecoder().decode(Held.self, from: cases("held_word_vectors")).cases
		XCTAssertGreaterThan(all.count, 5)
		for item in all {
			let words = try Fixtures.words()
			if item.again == true { words.keep(item.word) }
			let typist = Typist(
				layout: try Fixtures.layout("ergopti"), hotstrings: Hotstrings(), spaces: try Fixtures.spaces(), words: words, target: Field())
			typist.options.learns = item.learns
			let isTyped = item.offered == "typed"
			let tip = Tip(label: isTyped ? "« \(item.word) »" : item.word, kind: isTyped ? .keep : .word, removed: item.word)
			let answers = typist.answers(tip)
			XCTAssertEqual(answers.map(SharedCasesTests.name), item.answers, "\(item.offered) \(item.word)")
			guard case .learn(let word)? = answers.first else { continue }
			typist.answer(answers[0], tip)
			XCTAssertTrue(words.knows(word), "\(word) is known from now on")
			XCTAssertEqual(typist.answers(tip), [], "\(word) is learned once")
		}
	}

	private struct Raised: Decodable {
		struct Case: Decodable {
			let before: String
			let up: Bool
			let words: Bool?
		}

		let cases: [Case]
	}

	/// Shift opens where Android opens it, and the words offered there agree.
	func testShiftOpensAtTheStartOfASentence() throws {
		let all = try JSONDecoder().decode(Raised.self, from: cases("capital_vectors")).cases
		XCTAssertGreaterThan(all.count, 30)
		let words = try Fixtures.words(offered: ["fr", "en"])
		for item in all {
			var capitals = words.capitals
			let isStart = KeyboardModel.startsSentence(item.before)
			XCTAssertEqual(capitals.opens(item.before, isStart: isStart), item.up, "Shift after « \(item.before) »")
			XCTAssertEqual(words.takesCapital(item.before), item.words ?? item.up, "a word after « \(item.before) »")
		}
	}
}
