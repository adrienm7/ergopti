// apps/ergoptia/src/ios/tests/unit/HotstringsTests.swift

import XCTest

@testable import KeyboardCore

final class HotstringsTests: XCTestCase {
	/// Every shipped trigger, in four casings and five contexts, against what the web engine answers.
	func testAnswersAsTheWebEngine() throws {
		let hotstrings = try Fixtures.hotstrings(Fixtures.usualFamilies())
		let cases = try String(contentsOf: Fixtures.out.appendingPathComponent("cases.tsv"), encoding: .utf8)
		var count = 0
		var wrong: [String] = []
		for line in cases.split(separator: "\n") {
			let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(Hotstrings.unescape)
			let expected = f[2] == "-1" ? nil : Hotstrings.Edit(remove: Int(f[2])!, insert: f[3], restore: f[4])
			let answer = hotstrings.match(f[0], f[1])
			count += 1
			if answer != expected { wrong.append("\(line) => \(String(describing: answer))") }
		}
		XCTAssertGreaterThan(count, 100_000)
		XCTAssertEqual(wrong.count, 0, wrong.prefix(8).joined(separator: "\n"))
	}

	/// The letters of ASCII change without the tables of Unicode, and as these say.
	func testChangesPlainLettersAsUnicodeDoes() {
		for value in UInt8(0)..<128 {
			let scalar = Unicode.Scalar(value)
			XCTAssertEqual(Casing.lower(String(scalar)), scalar.properties.lowercaseMapping)
			XCTAssertEqual(Casing.upper(String(scalar)), scalar.properties.uppercaseMapping)
		}
		XCTAssertEqual(Casing.lower("ÉTÉ Σ★ß"), "été σ★ß")
		XCTAssertEqual(Casing.upper("été σς★ß"), "ÉTÉ ΣΣ★ß", "a letter that would become two stays")
	}

	func testSuggestsFromTheBeginningInTheCaseTyped() throws {
		let hotstrings = try Fixtures.hotstrings(["french_magickey"])
		let entry = try XCTUnwrap(hotstrings.suggest("Bj", max: 3).first { $0.trigger == "bjr★" })
		XCTAssertEqual(Hotstrings.output(entry, begun: "Bj"), "Bonjour")
		XCTAssertEqual(Hotstrings.output(entry, begun: "BJ"), "BONJOUR")
		XCTAssertTrue(hotstrings.suggest("b", max: 3).isEmpty, "one letter calls for nothing")
	}

	/// The active ones are found by their abbreviation or by their text, whatever its capitals and accents.
	func testASearchFindsTheActiveOnes() throws {
		let hotstrings = Hotstrings()
		hotstrings.add("bjr★", "bonjour", [], priority: 0)
		hotstrings.add("adr", "12 rue de l’Église\n75000 Paris", [], priority: 0)
		hotstrings.add("cœ", "Cœur", [], priority: 0)
		for (asked, found) in [
			("BÔNJ", ["bjr★"]), ("adr", ["adr"]), ("eglise", ["adr"]), ("coeur", ["cœ"]), (" jour ", ["bjr★"]), ("r★", ["bjr★"]),
			("zzz", []), ("", ["bjr★", "adr", "cœ"])
		] { XCTAssertEqual(hotstrings.find(asked).map(\.trigger), found, asked) }
	}

	/// A screen reader hears of a hotstring once: when the star would write it, not at each letter.
	func testAHotstringIsAnnouncedOnce() {
		func tip(_ label: String, _ kind: Tip.Kind) -> Tip { Tip(label: label, kind: kind, removed: "") }
		let (word, waits, ready) = (tip("bon", .word), tip("bonne", .hotstring(left: "n★")), tip("bonjour", .hotstring(left: "★")))
		XCTAssertNil(Tip.announced(in: [word, waits], after: []))
		XCTAssertEqual(Tip.announced(in: [word, waits, ready], after: [word]), ready)
		XCTAssertNil(Tip.announced(in: [ready, word], after: [waits, ready]))
		XCTAssertEqual(ready.spoken(star: "Touche magique"), "Touche magique écrit bonjour")
	}

	private struct Chained: Decodable {
		struct Rule: Decodable {
			let trigger, replacement: String
			let auto, word_start: Bool
			let case_sensitive: Bool?
		}
		struct Vector: Decodable {
			let id, typed, end_char, expect_buffer: String
			let rules: [Rule]
			let max_arrows, expect_expansions: Int
			let end_char_consumed: Bool
		}
		let vectors: [Vector]
	}

	/// The text a hotstring writes triggers the next one, in one edit that gives back what was typed, as on a computer.
	func testAHotstringTriggersTheNextOne() throws {
		let file = Fixtures.out.appendingPathComponent("cases/cascade.cases.json")
		// On a phone only the magic key is taken out of the text.
		let vectors = try JSONDecoder().decode(Chained.self, from: Data(contentsOf: file)).vectors
			.filter { !$0.end_char_consumed || $0.end_char == Hotstrings.magic }
		XCTAssertGreaterThan(vectors.count, 13)
		for vector in vectors {
			let hotstrings = Hotstrings()
			hotstrings.links = vector.max_arrows
			for rule in vector.rules {
				var flags: Hotstrings.Flags = []
				if rule.auto { flags.insert(.immediate) }
				if rule.word_start { flags.insert(.wordStart) }
				if rule.case_sensitive == true { flags.insert(.sameCase) }
				hotstrings.add(rule.trigger, rule.replacement, flags, priority: 0)
			}
			var (text, edits) = ("", 0)
			for key in (vector.typed + vector.end_char).map(String.init) {
				guard let edit = hotstrings.match(text, key) else {
					text += key
					continue
				}
				edits += 1
				let kept = String(text.dropLast(edit.remove))
				XCTAssertEqual(kept + edit.restore, key == Hotstrings.magic ? text : text + key, vector.id)
				text = kept + edit.insert
			}
			XCTAssertEqual(text, vector.expect_buffer, vector.id)
			XCTAssertEqual(edits, vector.expect_expansions, vector.id)
		}
	}

	/// A chain ends with the first final text, whichever link it is.
	func testAFinalTextEndsAChain() {
		let texts = ["ab", "cd", "ef", "gh"]
		for last in 0..<3 {
			let hotstrings = Hotstrings()
			hotstrings.links = 4
			for i in 0..<3 {
				hotstrings.add(texts[i], texts[i + 1], i == last ? [.wordStart, .final] : [.wordStart], priority: 0)
			}
			let edit = hotstrings.press("ab", " ")
			XCTAssertEqual(edit?.insert, texts[last + 1] + " ")
			XCTAssertEqual(edit?.restore, "ab ")
		}
	}

	/// A longer hotstring that would take the space of the user ends the chain before a shorter one.
	func testALongerOneThatTakesTheSpaceEndsAChain() {
		let hotstrings = Hotstrings()
		hotstrings.links = 4
		hotstrings.add("ab", "cd", [.wordStart], priority: 0)
		hotstrings.add("cd", "ef", [.wordStart], priority: 0)
		hotstrings.add("cd ", "gh", [.wordStart, .immediate], priority: 0)
		XCTAssertEqual(hotstrings.press("ab", " ")?.insert, "cd ")
	}

	/// A hotstring that would swallow the space that ended the word stops the chain, unless the next one matters more.
	func testAChainStopsAtAHotstringThatTakesTheSpace() throws {
		for (trigger, priority, text) in [("deux ", 0, "deux "), ("eux ", 0, "deux "), ("eux ", 1, "trois ")] {
			let hotstrings = Hotstrings()
			hotstrings.links = 3
			hotstrings.add("un", "deux", [], priority: 0)
			hotstrings.add("deux", "trois", [], priority: priority)
			hotstrings.add(trigger, "non", .immediate, priority: 0)
			let edit = try XCTUnwrap(hotstrings.match("un", " "))
			XCTAssertEqual([edit.insert, edit.restore], [text, "un "], trigger)
			XCTAssertEqual(edit.remove, 2)
		}
	}
}
