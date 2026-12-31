// apps/ergoptia/src/ios/tests/unit/EmojiListTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The search and the counts on a short list of emojis, whose every line is known.
final class EmojiListTests: XCTestCase {
	private static let list = "1\n# Animaux\n🐱\tchat\n🐶\tchien\n🦁\tlion\n# Gestes\n👋\tcoucou\t👋🏻 👋🏿"

	/// The names of a few emojis as the application reads them (emoji-names.mjs), a line for each: names, a bar, keywords.
	private static func packed(_ lines: String) -> Data {
		var places: [[UInt8]: [Int]] = [:]
		let emojis = lines.split(separator: "\n")
		for (at, line) in emojis.enumerated() {
			let parts = line.split(separator: "|", omittingEmptySubsequences: false)
			for (slot, name) in parts[0].split(separator: ";").enumerated() {
				for word in name.split(separator: " ") { places[Array(word.utf8), default: []].append(at * 8 + slot) }
			}
			for word in parts.dropFirst().joined().split(separator: " ") { places[Array(word.utf8), default: []].append(at * 8 + 7) }
		}
		let words = places.sorted { $0.key.lexicographicallyPrecedes($1.key) }
		let letters = words.flatMap(\.key)
		let head = [emojis.count, words.count, letters.count, words.count, words.reduce(0) { $0 + $1.value.count }]
		var file: [UInt8] = head.flatMap { [0, 0, UInt8($0 >> 8), UInt8($0 & 255)] }
		file += words.map { UInt8($0.value[0] >> 8) }
		file += words.map { _ in 0 }
		file += words.map { UInt8($0.key.count) }
		file += words.map { UInt8($0.value.count) }
		for word in words { file += zip(word.value.dropFirst(), word.value).map { UInt8($0 - $1) } }
		file += words.map { UInt8($0.value[0] & 255) }
		return Data(file + letters)
	}

	private func emojis(_ words: String = "chat;minou|felin\nchien|toutou felin\nlion|chat sauvage\ncoucou;salut toi|main") throws -> Emojis {
		try Emojis(list: EmojiListTests.list, names: EmojiListTests.packed(words))
	}

	/// Two groups may hold the same emoji: it is used once.
	func testAnEmojiInTwoGroupsIsOne() throws {
		let twice = try Emojis(list: "1\n# A\n🐱\tchat\n# B\n🐱\tchat", names: EmojiListTests.packed("chat\nchat"))
		XCTAssertEqual(twice.mostUsed(["🐱": 1], usual: ["🐱"], max: 5).map(\.id), ["🐱"])
	}

	func testAListAndItsWordsMustAgree() {
		XCTAssertThrowsError(try emojis("chat\nchien")) { XCTAssertEqual("\($0)", "emoji names: 2 for 4 emojis") }
		XCTAssertThrowsError(try Emojis(list: "1\n# A\n🐱", names: EmojiListTests.packed("chat"))) { XCTAssertEqual("\($0)", "emojis: malformed line « 🐱 »") }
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
