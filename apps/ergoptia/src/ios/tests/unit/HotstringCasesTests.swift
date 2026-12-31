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

	/// Both small sigmas end a word.
	func testAGreekWordIsFoundByEitherSigma() {
		hotstrings.add("λογος", "λόγος", .immediate, priority: 1)
		XCTAssertEqual(hotstrings.match("λογο", "ς")?.insert, "λόγος")
		hotstrings.add("σας", "εσάς", .immediate, priority: 1)
		XCTAssertNil(hotstrings.match("σα", "σ"), "the last sigma is another letter for the case")
	}

	/// The longer one wins, then the more important one.
	func testTwoThatEndTogether() {
		hotstrings.add("ab★", "now", .immediate, priority: 5)
		hotstrings.add("cab", "long", [], priority: 1)
		XCTAssertEqual(hotstrings.match("cab", "★")?.insert, "now", "with its star it is as long, and more important")
		let other = Hotstrings()
		other.add("ab★", "now", .immediate, priority: 5)
		other.add("cab", "important", [], priority: 9)
		XCTAssertEqual(other.match("cab", "★")?.insert, "important")
		let longest = Hotstrings()
		longest.add("b★", "now", .immediate, priority: 9)
		longest.add("cab", "long", [], priority: 1)
		XCTAssertEqual(longest.match("cab", "★")?.insert, "long")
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
