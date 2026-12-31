// apps/ergoptia/src/ios/tests/unit/AutomaticSpaceTests.swift

import XCTest

@testable import KeyboardCore

/// The space written by itself after a hotstring or a word of the bar: the cases every system is held to.
final class AutomaticSpaceTests: XCTestCase {
	/// The fields where this keyboard writes no hotstring at all, or that iOS does not tell from another one.
	private static let elsewhere = Set(["address", "site", "code", "terminal"])
	private static let cursor = "‸"

	private let field = Field()

	/// The cases, each with what it does not say itself.
	private func cases() throws -> [[String: Any]] {
		let corpus = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.sharedCases("automatic_space.cases.json")) as? [String: Any])
		let defaults = try XCTUnwrap(corpus["defaults"] as? [String: Any])
		return try XCTUnwrap(corpus["vectors"] as? [[String: Any]]).map { defaults.merging($0) { $1 } }
	}

	/// A keyboard that knows one hotstring, and takes no word for a mistake.
	private func typist(_ hotstring: (trigger: String, output: String)?, language: String = "fr") throws -> Typist {
		let hotstrings = Hotstrings()
		if let hotstring {
			hotstrings.add(
				hotstring.trigger + Hotstrings.magic, hotstring.output, [.wordStart, .immediate], priority: Hotstrings.ownPriority)
		}
		let typist = Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: hotstrings, spaces: try Fixtures.spaces(), rules: try Fixtures.rules(),
			words: try Fixtures.words(offered: [language == "en" ? "en" : "fr"], phone: [language]), target: field)
		typist.options.correction = .off
		return typist
	}

	/// One key, by its name or by what it writes.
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

	func testTheSharedCases() throws {
		var played = 0
		for each in try cases() {
			func text(_ name: String) throws -> String { try XCTUnwrap(each[name] as? String, name) }
			if try AutomaticSpaceTests.elsewhere.contains(text("field")) { continue }
			let (name, typed, written) = (try text("name"), try text("typed"), each["written"] as? String)
			let typist = try typist(written.map { (typed, $0) }, language: text("language"))
			let isOn = try XCTUnwrap(each["enabled"] as? Bool)
			let isStar = try text("source") == "star"
			typist.options.hasSpaceAfterStar = isStar && isOn
			typist.options.hasSpaceAfterTip = !isStar && isOn
			(field.before, field.after) = (try text("before") + typed, try text("after"))
			for step in try XCTUnwrap(each["steps"] as? [[String]]) {
				if step[0] == "suggestion" {
					typist.take(Tip(label: try XCTUnwrap(written), kind: .word, removed: typed))
				} else {
					press(step[0], typist)
				}
				XCTAssertEqual(field.before + AutomaticSpaceTests.cursor + field.after, step[1], "\(name), \(step[0])")
			}
			played += 1
		}
		XCTAssertGreaterThan(played, 80, "the cases were not read")
	}

	/// Undo takes back the hotstring and its space at once.
	func testUndoTakesTheSpaceToo() throws {
		let typist = try typist(("bjr", "bonjour"))
		field.before = "bjr"
		typist.type(Hotstrings.magic)
		XCTAssertEqual(field.before, "bonjour ")
		typist.undo()
		XCTAssertEqual(field.before, "bjr")
	}
}
