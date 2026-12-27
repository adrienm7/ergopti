// apps/ergoptia/src/ios/tests/unit/PagesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the pages over the keys find: emojis and copied texts.
final class PagesTests: XCTestCase {
	private func data(_ path: String) throws -> Data { try Data(contentsOf: Fixtures.resources.appendingPathComponent(path)) }

	// ======= Emojis =======

	private func emojis() throws -> Emojis { try Emojis(list: Fixtures.text("emoji-list.txt"), words: data("emoji-words.txt")) }
	private func texts() throws -> Emojis.Texts { try Emojis.Texts(json: data("emoji.json")) }

	func testAnEmojiIsFoundInEachLanguage() throws {
		let (emojis, usual) = (try emojis(), try texts().usual)
		func first(_ text: String) -> String? { emojis.search(text, usual: usual).first?.id }
		for name in ["Cœur rouge", "red heart", "ROTES HERZ", "corazón rojo", "cuore rosso"] { XCTAssertEqual(first(name), "❤️", name) }
		XCTAssertEqual(first("Hundegesicht"), "🐶")
		XCTAssertTrue(emojis.search("drapeau france").contains { $0.id == "🇫🇷" })
		XCTAssertTrue(emojis.search("drapeau xqztk").isEmpty)
		XCTAssertTrue(emojis.search("  ").isEmpty)
	}

	/// What is used the most comes first among those that say as much.
	func testTheSearchPrefersWhatIsUsed() throws {
		let emojis = try emojis()
		let other = emojis.search("chat")[1].id
		XCTAssertEqual(emojis.search("chat", uses: [other: 1]).first?.id, other)
	}

	func testTheMostUsedAreCompletedByTheUsualOnes() throws {
		let (emojis, usual) = (try emojis(), try texts().usual)
		var uses: [String: Double] = [:]
		Emojis.use("🐶", in: &uses, now: 0)
		let most = emojis.mostUsed(uses, usual: usual, max: 5).map(\.id)
		XCTAssertEqual(most, ["🐶"] + usual.prefix(4))
	}

	func testEachGroupAndEachToneHasItsName() throws {
		let (emojis, texts) = (try emojis(), try texts())
		XCTAssertEqual(Set(emojis.groups.map(\.name)), Set(texts.titles.keys))
		let wave = try XCTUnwrap(emojis.groups.flatMap(\.emojis).first { $0.id == "👋" })
		XCTAssertEqual(wave.tones.count, 5)
		XCTAssertEqual(texts.name(wave, as: wave.tones[4]), "\(wave.name), peau foncée")
		XCTAssertEqual(texts.name(wave, as: wave.id), wave.name)
		XCTAssertEqual(emojis.keeping { $0 == "👋" }.groups.flatMap(\.emojis).map(\.tones), [[]], "tones the font lacks are not offered")
	}

	// ======= Copied texts =======

	private func clips(_ all: [Clips.Clip] = [], days: Int = 30, now: Double = 0) throws -> Clips {
		try Clips(all, days: days, rules: .init(json: data("clipboard.json")), now: now)
	}

	func testACopyIsKeptOnceAndFirst() throws {
		var clips = try clips()
		for (i, text) in ["un", "deux", "un", "  \n"].enumerated() { clips.add(text, now: Double(i)) }
		XCTAssertEqual(clips.all.map(\.text), ["un", "deux"])
		clips.pin("deux", true)
		clips.add("trois", now: 5)
		XCTAssertEqual(clips.found("").map(\.text), ["deux", "trois", "un"], "the pinned ones first")
		clips.add("deux", now: 6)
		XCTAssertTrue(clips.all[0].isPinned, "copied again, it stays pinned")
		clips.clear()
		XCTAssertEqual(clips.all.map(\.text), ["deux"])
	}

	func testTextsLeaveAfterTheirTime() throws {
		let day = 24.0 * 3600
		var all = try clips()
		for (text, at) in [("vieux", 0.0), ("épinglé", 0), ("neuf", 29 * day), ("482913", 29 * day)] { all.add(text, now: at) }
		all.pin("épinglé", true)
		let later = try clips(all.all, now: 30.5 * day)
		XCTAssertEqual(Set(later.all.map(\.text)), ["épinglé", "neuf"], "a code serves once")
		XCTAssertTrue(try clips(all.all, days: -1).all.isEmpty)
		XCTAssertEqual(try clips(all.all, days: 0, now: 29 * day).all.count, 4)
	}

	func testATextIsFoundByItsWordsAndByWhatItIs() throws {
		var clips = try clips()
		for text in ["https://example.org/page", "Élan du matin", "moi@example.org", "#6cb6ff"] { clips.add(text, now: 0) }
		XCTAssertEqual(clips.found("elan mat").map(\.text), ["Élan du matin"])
		XCTAssertEqual(clips.found("lien").map(\.text), ["https://example.org/page"])
		XCTAssertEqual(clips.found("couleur").map(\.text), ["#6cb6ff"])
		XCTAssertTrue(clips.found("soir").isEmpty)
	}

	func testTheKeysWriteInTheSearch() {
		let text = SearchText()
		var (seen, entered) = ([String](), 0)
		text.onChange = { seen.append($0) }
		text.onEnter = { entered += 1 }
		text.insert("chat")
		text.move(-2)
		text.deleteBackward()
		XCTAssertEqual(text.text, "cat")
		text.move(-9)
		text.deleteBackward()
		text.insert("\n")
		XCTAssertEqual(entered, 1)
		XCTAssertEqual(text.text, "cat")
		XCTAssertEqual(seen.last, "cat")
	}
}
