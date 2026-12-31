// apps/ergoptia/src/ios/tests/screens/keyboard/EmojiPageTests.swift

import KeyboardCore
import UIKit
import XCTest

/// The page of the emojis as the user has it: its groups, what a touch writes, and the skin tones.
@MainActor
final class EmojiPageTests: ScreenTests {
	private static let light = "👍🏻"

	private let keys = Keys()
	private var page: EmojiPage!
	private var written: [String] = []

	private func open(uses: [String: Double] = [:], tones: [String: String] = [:]) throws {
		page = EmojiPage(
			emojis: try Store.files.emojis(), texts: try Store.carried.emojiTexts(), uses: uses, tones: tones, look: Pages.look(try Pages.settings()))
		page.host = keys
		page.onEmoji = { [weak self] in self?.written.append($1) }
		show(page)
	}

	private var tabs: [Reader.Said] { screen.all.filter { $0.id.hasPrefix("emoji-group-") } }
	private var titles: [String] { screen.all.filter(\.isTitle).map(\.name) }
	/// What is drawn on the cards, in their order.
	private var drawn: [String] { screen.cards.compactMap { ($0.contentView.subviews.first as? UILabel)?.text } }

	func testShowsTheMostUsedOnesFirst() throws {
		try open(uses: ["🐱": 2, "🐶": 1])
		XCTAssertEqual(Array(drawn.prefix(3)), ["🐱", "🐶", "😂"], "those of the user, then the usual ones")
		XCTAssertEqual(titles.first, "Les plus utilisés")
		XCTAssertEqual(tabs.count, 10)
		XCTAssertEqual(tabs.filter(\.isChosen).map(\.name), ["Les plus utilisés"])
	}

	func testATouchWritesTheEmoji() throws {
		try open(uses: ["🐱": 2])
		let name = try XCTUnwrap(screen.cards.first?.accessibilityLabel)
		XCTAssertFalse(name.isEmpty, "VoiceOver names each emoji")
		try screen.tap(card: name)
		XCTAssertEqual(written, ["🐱"])
	}

	func testATabGoesToItsGroup() throws {
		try open()
		let last = try XCTUnwrap(tabs.last)
		try screen.tap(last.id)
		XCTAssertEqual(tabs.filter(\.isChosen).map(\.name), [last.name])
		XCTAssertTrue(titles.contains(last.name))
		XCTAssertFalse(titles.contains("Les plus utilisés"), "the list moved")
		let second = tabs[1]
		try screen.tap(second.id)
		XCTAssertEqual(titles.first, second.name)
	}

	func testTheSearchFindsAnEmojiAndEnterWritesIt() throws {
		try open()
		try screen.tap("page-search")
		XCTAssertEqual(tabs.count, 0, "the keys need the room of the tabs")
		try keys.type("chat", screen)
		let first = try XCTUnwrap(drawn.first)
		let name = try XCTUnwrap(screen.cards.first?.accessibilityLabel)
		XCTAssertTrue(name.lowercased().contains("chat"), "« \(name) » is no cat")
		try keys.type("\n", screen)
		XCTAssertEqual(written, [first])
		try keys.type("zzzz", screen)
		XCTAssertTrue(screen.has("Aucun emoji pour « chatzzzz »"), "\(screen.names)")
	}

	func testChoosesASkinTone() throws {
		try open(uses: ["👍": 1])
		var chosen: [String] = []
		page.onTone = { chosen += [$0.id, $1] }
		let thumb = try XCTUnwrap(screen.cards.first)
		XCTAssertEqual(thumb.accessibilityHint, "Appui long : couleurs de peau")
		let name = try XCTUnwrap(thumb.accessibilityLabel)
		try screen.act("Couleurs de peau", on: name)
		let tones = screen.all.filter { $0.id == "tone" }
		XCTAssertEqual(tones.count, 6)
		XCTAssertEqual(Set(tones.map(\.name)).count, 6, "each has a name of its own")
		XCTAssertEqual(tones[0].name, name)
		try screen.tap(tones[1].name)
		XCTAssertEqual(written, [Self.light])
		XCTAssertEqual(chosen, ["👍", Self.light])
		XCTAssertEqual(drawn.first, Self.light, "it is drawn so from now on")
		XCTAssertFalse(screen.has("tone"), "they leave with the choice")
	}

	func testAnEmojiWithoutToneOffersNone() throws {
		try open(uses: ["🐱": 1], tones: ["👍": Self.light])
		let cat = try XCTUnwrap(screen.cards.first)
		XCTAssertNil(cat.accessibilityHint)
		XCTAssertEqual(cat.accessibilityCustomActions?.count ?? 0, 0)
		XCTAssertTrue(drawn.contains(Self.light), "the tone chosen before is kept")
	}
}
