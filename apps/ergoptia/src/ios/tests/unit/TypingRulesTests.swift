// apps/ergoptia/src/ios/tests/unit/TypingRulesTests.swift

import XCTest

@testable import KeyboardCore

/// What the keys write, key after key, on every phone alike (typing_rules.cases.json, which says how a case reads).
final class TypingRulesTests: XCTestCase {
	private static let cursor = "‸"
	private let field = Field()

	private func hotstrings(_ mappings: [[String: Any]]) throws -> Hotstrings {
		let all = Hotstrings()
		for mapping in mappings {
			var flags: Hotstrings.Flags = []
			for (name, flag) in [("is_word", .wordStart), ("auto_expand", .immediate), ("is_case_sensitive", .sameCase)]
				as [(String, Hotstrings.Flags)] where mapping[name] as? Bool == true { flags.insert(flag) }
			all.add(
				try XCTUnwrap(mapping["trigger"] as? String), try XCTUnwrap(mapping["replacement"] as? String), flags,
				priority: mapping["priority"] as? Int ?? 0)
		}
		return all
	}

	private func model(_ one: [String: Any]) throws -> KeyboardModel {
		let changes = try XCTUnwrap(one["settings"] as? [String: Any])
		func change(_ settings: inout Settings) {
			for (id, value) in changes { settings[id] = (value as? String).map { .text($0) } ?? .flag(value as? Bool == true) }
		}
		let words = try Fixtures.words(change)
		let model: KeyboardModel = try Fixtures.model(field, words, hotstrings: hotstrings(XCTUnwrap(one["mappings"] as? [[String: Any]]))) {
			$0["caps"] = .flag(false)
			change(&$0)
		}
		var manners = FieldManners()
		switch try XCTUnwrap(one["field"] as? String) {
		case "address": model.start(.mail)
		case "search":
			manners.isSearch = true
			model.start(.text, manners)
		case "code":
			manners.isCode = true
			model.start(.text, manners)
		default: model.start(.text)
		}
		words.place(model.neighbours)
		return model
	}

	private func press(_ key: String, _ typist: Typist) {
		switch key {
		case "space": typist.type(" ")
		case "enter": typist.enter()
		case "backspace": typist.back()
		case "left", "right":
			field.move(key == "left" ? -1 : 1)
			typist.moved()
		default: typist.type(key)
		}
	}

	func testEveryCase() throws {
		let file = try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/typing_rules.cases.json"))
		let all = try XCTUnwrap(JSONSerialization.jsonObject(with: file) as? [String: Any])
		let usual = try XCTUnwrap(all["defaults"] as? [String: Any])
		let cases = try XCTUnwrap(all["cases"] as? [[String: Any]])
		XCTAssertGreaterThan(cases.count, 40)
		for one in cases.map({ usual.merging($0) { $1 } }) {
			let name = try XCTUnwrap(one["name"] as? String)
			let typist = try model(one).typist
			(field.before, field.after) = (try XCTUnwrap(one["before"] as? String), try XCTUnwrap(one["after"] as? String))
			var shown: String { field.before + TypingRulesTests.cursor + field.after }
			for scalar in (one["typed"] as? String ?? "").unicodeScalars { typist.type(String(scalar)) }
			if let screen = one["screen"] as? String { XCTAssertEqual(shown, screen, name) }
			for step in one["steps"] as? [[String]] ?? [] {
				press(step[0], typist)
				XCTAssertEqual(shown, step[1], "\(name): \(step[0])")
			}
		}
	}

	/// The same hotstrings leave the same text as on the computers, but for a final result, which no phone knows: its text
	/// begins another trigger here.
	func testEverySequence() throws {
		let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.sharedCases("sequence_vectors.json")) as? [String: Any])
		let cases = try XCTUnwrap(all["vectors"] as? [[String: Any]])
		let played = cases.filter { !($0["mappings"] as? [[String: Any]] ?? []).contains { $0["final_result"] as? Bool == true } }
		XCTAssertEqual(played.count, cases.count - 1, "one is final")
		let usual: [String: Any] = ["field": "text", "settings": ["correct": "off", "starSpace": false] as [String: Any]]
		for one in played.map({ usual.merging($0) { $1 } }) {
			(field.before, field.after) = ("", "")
			let typist = try model(one).typist
			for scalar in try XCTUnwrap(one["typed"] as? String).unicodeScalars { typist.type(String(scalar)) }
			XCTAssertEqual(field.before, (one["expected"] as? [String: Any])?["screen"] as? String, one["id"] as? String ?? "")
		}
	}
}
