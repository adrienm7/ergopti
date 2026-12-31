// apps/ergoptia/src/ios/tests/unit/EmojiShelfTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the page of the emojis lists and says, without its views.
final class EmojiShelfTests: XCTestCase {
	private static let list = "1\n# A\n🐱\tchat\n👍\tpouce\t👍🏻 👍🏿\n# Inconnu\n🐶\tchien"
	private static let words = "chat\npouce\nchien"

	private func shelf(uses: [String: Double] = [:], tones: [String: String] = [:]) throws -> EmojiShelf {
		let (words, texts) = try (Data(Self.words.utf8), Data(Fixtures.text("emoji.json").utf8))
		return EmojiShelf(
			emojis: try Emojis(list: Self.list, words: words), texts: try Emojis.Texts(json: texts), uses: uses, tones: tones)
	}

	private func listed(_ shelf: EmojiShelf) -> [[String]] { shelf.sections.map { [$0.title] + $0.emojis.map(\.id) } }

	func testTheMostUsedComeBeforeTheGroups() throws {
		var shelf = try shelf(uses: ["🐶": 9, "👍": 5])
		XCTAssertNil(shelf.first)
		shelf.fill(nil, most: 2)
		XCTAssertEqual(listed(shelf), [["Les plus utilisés", "🐶", "👍"], ["A", "🐱", "👍"], ["Inconnu", "🐶"]])
		XCTAssertEqual(shelf.first?.id, "🐶")
		XCTAssertNil(shelf.notice)
		shelf.fill(nil, most: 1)
		XCTAssertEqual(listed(shelf)[0], ["Les plus utilisés", "🐶"])
	}

	func testAKnownGroupHasItsTitle() throws {
		let texts = try Emojis.Texts(json: Data(Fixtures.text("emoji.json").utf8))
		let (name, title) = try XCTUnwrap(texts.titles.first { $0.key != $0.value })
		var shelf = EmojiShelf(
			emojis: try Emojis(list: "1\n# \(name)\n🐱\tchat", words: Data("chat".utf8)), texts: texts, uses: [:], tones: [:])
		shelf.fill(nil, most: 1)
		XCTAssertEqual(shelf.tabs.map(\.title), ["Les plus utilisés", title])
		XCTAssertEqual(shelf.tabs.map(\.symbol), ["clock", "face.smiling"])
	}

	func testASearchListsWhatItFinds() throws {
		var shelf = try shelf(uses: ["🐶": 9])
		shelf.fill("cha", most: 1)
		XCTAssertEqual(listed(shelf), [["", "🐱"]])
		shelf.fill(" ", most: 1)
		XCTAssertEqual(listed(shelf), [["", "🐶"]], "nothing asked yet: the most used")
		shelf.fill("zzz", most: 1)
		XCTAssertEqual(shelf.notice, "Aucun emoji pour « zzz »")
		XCTAssertNil(shelf.first)
		shelf.fill(nil, most: 1)
		XCTAssertNil(shelf.notice, "the search is closed")
	}

	func testATabLeadsToAGroupThatHoldsSomething() throws {
		var shelf = try shelf()
		XCTAssertFalse(shelf.has(group: 0))
		shelf.fill(nil, most: 1)
		XCTAssertEqual((0...3).map { shelf.has(group: $0) }, [true, true, true, false])
		XCTAssertFalse(shelf.stand(on: 0), "its tab is lit already")
		XCTAssertTrue(shelf.stand(on: 2))
		XCTAssertEqual(shelf.current, 2)
		XCTAssertFalse(shelf.stand(on: 2))
		shelf.fill(nil, most: 0)
		XCTAssertFalse(shelf.has(group: 0), "no room for the most used")
	}

	func testTheToneChosenIsWrittenFromThenOn() throws {
		var shelf = try shelf(tones: ["🐱": "🐱"])
		shelf.fill(nil, most: 1)
		let (cat, thumb) = (shelf.sections[1].emojis[0], shelf.sections[1].emojis[1])
		XCTAssertEqual(shelf.choices(cat), [])
		XCTAssertEqual(shelf.choices(thumb), ["👍", "👍🏻", "👍🏿"], "the plain one first")
		XCTAssertEqual([shelf.written(thumb), shelf.name(thumb)], ["👍", "pouce"])
		shelf.choose("👍🏿", for: thumb)
		XCTAssertEqual(shelf.written(thumb), "👍🏿")
		XCTAssertNotEqual(shelf.name(thumb), "pouce", "the name says the tone")
		XCTAssertEqual(shelf.name(thumb), shelf.name(thumb, as: "👍🏿"))
		shelf.choose("👍", for: thumb)
		XCTAssertEqual(shelf.written(thumb), "👍")
		XCTAssertEqual(shelf.written(cat), "🐱")
	}
}
