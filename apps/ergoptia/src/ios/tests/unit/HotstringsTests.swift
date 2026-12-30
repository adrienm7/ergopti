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
	}
}
