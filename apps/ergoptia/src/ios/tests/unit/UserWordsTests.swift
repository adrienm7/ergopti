// apps/ergoptia/src/ios/tests/unit/UserWordsTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary

/// What the typing of the user teaches: how much is kept, what goes first, and what a saved text may hold.
final class UserWordsTests: XCTestCase {
	private func memory(most: Int = 5000, longest: Int = 30, times: Int = 1) throws -> UserWords {
		let rules = try Rules("[learning]\nmin_times = \(times)\nmax_entries = \(most)\nmax_word_length = \(longest)")
		return try UserWords(Tiny.letters(), rules)
	}

	private func units(_ text: String) -> Units { Units(text.utf16) }

	private func type(_ words: UserWords, _ before: String, _ word: String) throws { words.learn(try Tiny.place(before), units(word)) }

	/// Neither what is no word nor what no word is as long as is kept.
	func testWhatIsNoWordIsNotLearned() throws {
		let words = try memory(longest: 5)
		for text in ["", "a1", "日本", "abcdef"] {
			try type(words, "je ", text)
			words.keep(units(text))
		}
		XCTAssertEqual(words.all(), [])
		try type(words, "je ", "abcde")
		XCTAssertEqual(words.save(), "1\t1\tabcde\n1\t2\tje abcde\n")
		try type(words, "longueur ", "ab")
		XCTAssertFalse(words.save().contains("longueur"), "the word before is too long as well")
	}

	/// The least typed goes first, then the oldest: a pair as well as a word.
	func testTheLeastUsedGoesFirst() throws {
		let words = try memory(most: 3)
		for word in ["un", "un", "deux", "trois"] { try type(words, "", word) }
		XCTAssertEqual(words.all(), ["deux", "trois", "un"])
		try type(words, "", "quatre")
		XCTAssertEqual(words.all(), ["quatre", "trois", "un"], "« deux » is the oldest of those typed once")
		try type(words, "un ", "un")
		XCTAssertEqual(words.all(), ["quatre", "un"], "the pair took the place of « trois »")
		try type(words, "un ", "quatre")
		XCTAssertEqual(words.save(), "2\t8\tquatre\n3\t6\tun\n1\t9\tun quatre\n", "the first pair went, and not the second")
	}

	func testAForgottenWordLeavesNoPair() throws {
		let words = try memory()
		for (before, word) in [("un ", "deux"), ("deux ", "trois"), ("un ", "trois")] { try type(words, before, word) }
		words.forget(units("a1"))
		words.forget(units("quatre"))
		XCTAssertEqual(words.all(), ["deux", "trois"])
		words.forget(units("Deux"))
		XCTAssertEqual(words.all(), ["trois"])
		XCTAssertFalse(words.save().contains("deux"))
		XCTAssertTrue(words.save().contains("un trois"))
		words.clear()
		XCTAssertEqual(words.save(), "")
	}

	func testTheMemoryComesBackAsItWas() throws {
		let words = try memory(times: 2)
		try type(words, "je ", "vois")
		words.keep(units("Zorblax"))
		let saved = words.save()
		XCTAssertTrue(saved.contains("\tzorblax\tkept\n"))
		let again = try memory(times: 2)
		try again.load(saved)
		XCTAssertEqual(again.save(), saved)
		XCTAssertTrue(again.isKept(units("zorblax")))
		XCTAssertFalse(again.isKept(units("vois")))
		XCTAssertTrue(again.knows(units("zorblax")), "kept once, it is known")
		XCTAssertFalse(again.knows(units("vois")), "typed once only")
		try type(again, "", "vois")
		XCTAssertTrue(again.save().hasPrefix("2\t4\tvois\n"), "the clock goes on: \(again.save())")
	}

	func testADamagedMemoryIsRefused() throws {
		for (line, reason) in [
			("1\t2", "malformed"), ("1\t2\tmot\tother", "malformed"), ("x\t2\tmot", "malformed"), ("1\tx\tmot", "malformed"),
			("1\t2\t", "a line without a word"), ("1\t2\t ", "a line without a word")
		] {
			XCTAssertThrowsError(try memory().load("1\t1\tbon\n" + line), line) { XCTAssertTrue("\($0)".contains(reason), "\(line): \($0)") }
		}
	}

	/// What one goes on with is the longer word typed most, then the first of the alphabet.
	func testTheUsualEndOfAWord() throws {
		let words = try memory()
		for word in ["bonjour", "bonsoir", "bonsoir", "bonbon", "bonbon", "bon"] { try type(words, "", word) }
		XCTAssertEqual(words.usual(from: units("bon")), units("bonbon"))
		XCTAssertEqual(words.usual(from: units("bonj")), units("bonjour"))
		XCTAssertNil(words.usual(from: units("bonjour")), "it has no end")
		XCTAssertNil(words.usual(from: []))
	}

	/// Each doubling of the times counts, up to a limit.
	func testAWordTypedOftenCountsMore() throws {
		let words = try memory(times: 2)
		var gains: [Int?] = []
		for _ in 0..<200 {
			try type(words, "", "mot")
			gains.append(words.extra(of: units("mot")))
		}
		XCTAssertNil(gains[0])
		XCTAssertEqual([gains[1], gains[2], gains[3], gains[7], gains[199]], [0, 0, 2, 4, 10])
	}
}
