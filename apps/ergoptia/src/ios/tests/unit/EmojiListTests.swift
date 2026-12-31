// apps/ergoptia/src/ios/tests/unit/EmojiListTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The search and the counts on a short list of emojis, whose every line is known.
final class EmojiListTests: XCTestCase {
	private static let list = "1\n# Animaux\n🐱\tchat\n🐶\tchien\n🦁\tlion\n# Gestes\n👋\tcoucou\t👋🏻 👋🏿"

	private func emojis(_ words: String = "chat;minou|felin\nchien|toutou felin\nlion|chat sauvage\ncoucou;salut toi|main") throws -> Emojis {
		try Emojis(list: EmojiListTests.list, words: Data(words.utf8))
	}

	/// The last line may end the file or not.
	func testTheLastLineIsFoundInBothFiles() throws {
		let words = "chat\nchien\nlion\ncoucou"
		for words in [words, words + "\n"] { XCTAssertEqual(try emojis(words).search("coucou").map(\.id), ["👋"]) }
	}

	/// Two groups may hold the same emoji: it is used once.
	func testAnEmojiInTwoGroupsIsOne() throws {
		let twice = try Emojis(list: "1\n# A\n🐱\tchat\n# B\n🐱\tchat", words: Data("chat\nchat".utf8))
		XCTAssertEqual(twice.mostUsed(["🐱": 1], usual: ["🐱"], max: 5).map(\.id), ["🐱"])
	}

	func testAListAndItsWordsMustAgree() {
		XCTAssertThrowsError(try emojis("chat\nchien")) { XCTAssertEqual("\($0)", "emojis: 2 lines of words for 4") }
		XCTAssertThrowsError(try Emojis(list: "1\n# A\n🐱", words: Data("chat".utf8))) { XCTAssertEqual("\($0)", "emojis: malformed line « 🐱 »") }
	}

	func testAWholeWordComesBeforeABeginning() throws {
		let emojis = try emojis()
		XCTAssertEqual(emojis.search("chat").map(\.id), ["🐱", "🦁"], "the name, then the word beside it")
		XCTAssertEqual(emojis.search("ch").map(\.id), ["🐱", "🐶", "🦁"])
		XCTAssertEqual(emojis.search("hat"), [], "no word begins so")
		XCTAssertEqual(emojis.search("felin chien").map(\.id), ["🐶"], "both words")
		XCTAssertEqual(emojis.search("!?"), [])
	}

	/// One that the font of the phone lacks is found by no word.
	func testAnEmojiLeftOutIsNotFound() throws {
		let kept = try emojis().keeping { $0 != "🐱" }
		XCTAssertEqual(kept.search("chat").map(\.id), ["🦁"])
		XCTAssertEqual(kept.named("chat", uses: [:], max: 5), ["🦁"])
		XCTAssertEqual(try emojis().keeping { !$0.contains("🏻") }.groups.last?.emojis.first?.tones, [])
	}

	func testTheMostUsedIsNamedFirst() throws {
		let emojis = try emojis()
		XCTAssertEqual(emojis.named("felin", uses: [:], max: 5), ["🐱", "🐶"])
		XCTAssertEqual(emojis.named("felin", uses: ["🐱": 1, "🐶": 2], max: 5), ["🐶", "🐱"])
		XCTAssertEqual(emojis.named("felin", uses: ["🐶": 2], max: 1), ["🐶"])
		XCTAssertEqual(emojis.named("salut toi", uses: [:], max: 5), ["👋"])
		XCTAssertEqual(emojis.named("salut", uses: [:], max: 5), [], "a part of a name says too little")
		XCTAssertEqual(emojis.named("tres", uses: [:], max: 5), [])
		XCTAssertEqual(emojis.named("minou", uses: [:], max: 5, names: [1]), ["🐱"])
		XCTAssertEqual(emojis.named("minou", uses: [:], max: 5, names: [0]), [], "a name in another language")
		XCTAssertEqual(emojis.named("felin", uses: [:], max: 5, names: []), ["🐱", "🐶"], "a word of no language")
	}

	/// Two uses count more than one, and an old habit gives way to a new one.
	func testACountFades() throws {
		let day = 24.0 * 3600
		var uses: [String: Double] = [:]
		for _ in 0..<3 { Emojis.use("🐱", in: &uses, now: 0) }
		Emojis.use("🐶", in: &uses, now: 0)
		XCTAssertGreaterThan(try XCTUnwrap(uses["🐱"]), try XCTUnwrap(uses["🐶"]))
		XCTAssertEqual(try emojis().mostUsed(uses, usual: ["🦁", "🐱", "?"], max: 5).map(\.id), ["🐱", "🐶", "🦁"])
		Emojis.use("🐶", in: &uses, now: 60 * day)
		XCTAssertEqual(try emojis().mostUsed(uses, usual: [], max: 1).map(\.id), ["🐶"])
		XCTAssertEqual(try emojis().mostUsed(["🐶": 1, "🐱": 1], usual: [], max: 5).count, 2)
	}
}
