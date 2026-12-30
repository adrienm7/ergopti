// apps/ergoptia/src/ios/tests/unit/HotstringCasesTests.swift

import XCTest

@testable import KeyboardCore

/// The choices between two hotstrings, and the case each of them takes.
final class HotstringCasesTests: XCTestCase {
	private let hotstrings = Hotstrings()

	func testAFamilyThatCannotBeReadIsAnError() throws {
		for line in ["a\tb\t0", "a\tb\tx\t1", "a\tb\t0\tx", "a\tb\t0\t1\t2"] {
			XCTAssertThrowsError(try hotstrings.add(lines: line), line) { XCTAssertEqual("\($0)", "hotstrings: malformed line « \(line) »") }
		}
		XCTAssertEqual(hotstrings.count, 0)
		try hotstrings.add(lines: "a\tb\\nc\\td\t2\t1\n\ne\tf\t2\t1")
		XCTAssertEqual(hotstrings.count, 2)
		XCTAssertEqual(hotstrings.match("", "a")?.insert, "b\nc\td")
	}

	/// The text that the keys leave, each looking for its hotstring.
	private func typed(_ rules: [[String: Any]], _ keys: String) throws -> String {
		let all = Hotstrings()
		for rule in rules {
			var flags: Hotstrings.Flags = []
			for (name, flag) in [("word_start", .wordStart), ("auto", .immediate), ("case_sensitive", .sameCase), ("final_result", .final)]
				as [(String, Hotstrings.Flags)] where rule[name] as? Bool == true { flags.insert(flag) }
			all.add(
				try XCTUnwrap(rule["trigger"] as? String), try XCTUnwrap(rule["replacement"] as? String), flags,
				priority: try XCTUnwrap(rule["priority"] as? Int))
		}
		return keys.map(String.init).reduce("") { text, key in
			let announced = all.match(text, key)
			let edit = all.press(text, key)
			XCTAssertEqual(announced, edit, keys)
			return edit.map { String(text.dropLast($0.remove)) + $0.insert } ?? text + key
		}
	}

	/// What follows a final text, as on the computers, which replay the same file.
	func testAFinalTextIsNeverMatchedAgain() throws {
		let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.sharedCases("final_result_vectors.json")) as? [String: Any])
		let told = try XCTUnwrap(all["vectors"] as? [[String: Any]])
		XCTAssertGreaterThanOrEqual(told.count, 10)
		for one in told {
			let left = try typed(XCTUnwrap(one["rules"] as? [[String: Any]]), XCTUnwrap(one["typed"] as? String))
			XCTAssertEqual(left, one["expect_screen"] as? String, one["id"] as? String ?? "")
		}
		let matrix = try XCTUnwrap(all["matrix"] as? [String: Any])
		let trigger = try XCTUnwrap(matrix["trigger"] as? String)
		var played = 0
		// The two rules wait or not, and the case counts or not: eight ways.
		for way in 0..<8 {
			for output in try XCTUnwrap(matrix["output"] as? [String]) {
				for end in try XCTUnwrap(matrix["end_char"] as? [String]) {
					let rules: [[String: Any]] = [
						[
							"trigger": trigger, "replacement": output, "auto": way & 1 != 0, "word_start": true, "final_result": true,
							"priority": try XCTUnwrap(matrix["personal_priority"]), "case_sensitive": way & 2 != 0,
						],
						[
							"trigger": trigger, "replacement": try XCTUnwrap(matrix["bundled"]), "auto": way & 4 != 0, "word_start": true,
							"priority": try XCTUnwrap(matrix["bundled_priority"]),
						],
					]
					XCTAssertEqual(try typed(rules, trigger + end), output + end, "\(rules)")
					played += 1
				}
			}
		}
		XCTAssertEqual(played, 8 * 3 * 3)
	}

	/// Both small sigmas end a word.
	func testAGreekWordIsFoundByEitherSigma() {
		hotstrings.add("λογος", "λόγος", .immediate, priority: 1)
		XCTAssertEqual(hotstrings.match("λογο", "ς")?.insert, "λόγος")
		hotstrings.add("σας", "εσάς", .immediate, priority: 1)
		XCTAssertNil(hotstrings.match("σα", "σ"), "the last sigma is another letter for the case")
	}

	/// What is offered while the trigger is typed has the case it would be written in.
	func testTheCaseOfABeginning() throws {
		func output(_ flags: Hotstrings.Flags, _ typed: String) throws -> String? {
			let hotstrings = Hotstrings()
			hotstrings.add("bjR", "bonjour", flags, priority: 1)
			hotstrings.add("bjrs", "bonsoir", [], priority: 0)
			return hotstrings.suggest(typed, max: 5).first { $0.trigger == "bjR" }.flatMap { Hotstrings.output($0, begun: typed) }
		}
		XCTAssertEqual(try output([], "bj"), "bonjour")
		XCTAssertEqual(try output([], "Bj"), "Bonjour")
		XCTAssertEqual(try output([], "BJ"), "BONJOUR")
		XCTAssertNil(try output([], "bJ"), "no case of its own")
		XCTAssertEqual(try output(.fixedOutput, "BJ"), "bonjour")
		XCTAssertEqual(try output(.sameCase, "bjR"), "bonjour")
		XCTAssertNil(try output(.sameCase, "bjr"))
	}

	func testTheMostImportantIsOfferedFirst() {
		hotstrings.add("bonx", "un", [], priority: 1)
		hotstrings.add("bonyyy", "deux", [], priority: 7)
		hotstrings.add("bony", "trois", [], priority: 1)
		hotstrings.add("bonz", "un", [], priority: 0)
		hotstrings.add("bonjour", "bonjour", [], priority: 9)
		hotstrings.add("bonl", "deux\nlignes", [], priority: 9)
		XCTAssertEqual(hotstrings.suggest("bon", max: 9).map(\.output), ["deux", "un", "trois"])
		XCTAssertEqual(hotstrings.suggest("bon", max: 1).count, 1)
		XCTAssertEqual(hotstrings.suggest("bon", max: 0).count, 0)
		XCTAssertEqual(hotstrings.suggest("b", max: 9).count, 0)
	}
}
