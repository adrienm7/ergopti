// apps/ergoptia/src/ios/tests/unit/OwnDraftTests.swift

import Foundation
import XCTest

@testable import ErgoptiHotstrings
@testable import KeyboardCore

/// The hotstring added over the keys: what the form starts with and says, and where the addition goes.
final class OwnDraftTests: XCTestCase {
	private typealias Own = Settings.Own

	private struct Cases: Decodable {
		struct Case: Decodable { let selected, before, copied, text: String }
		struct Shape: Decodable {
			let high, wide: Double
			let rows: Int
			let isBeside, takesTurns: Bool
		}
		let cases: [Case]
		let shapes: [Shape]

		static func read() throws -> Cases {
			try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/own_form_vectors.json")))
		}
	}

	func testHowItStands() throws {
		let all = try Cases.read().shapes
		XCTAssertGreaterThan(all.count, 5)
		for item in all {
			let shape = OwnShape(high: item.high, wide: item.wide)
			XCTAssertEqual(shape.rows, item.rows, "\(item)")
			XCTAssertEqual([shape.isBeside, shape.takesTurns], [item.isBeside, item.takesTurns], "\(item)")
		}
	}

	func testWhatItStartsWith() throws {
		let all = try Cases.read().cases
		XCTAssertGreaterThan(all.count, 5)
		for item in all {
			XCTAssertEqual(OwnDraft.first(selected: item.selected, before: item.before, copied: item.copied), item.text, "\(item)")
		}
	}

	func testWhatItSays() {
		let own = [
			Own(trigger: "bj★", output: "bonjour"), Own(trigger: "qz", output: "quinze", flags: Exchange.Flag.immediate),
			Own(trigger: "abcd★x", output: "alphabet")
		]
		var draft = OwnDraft(own, output: "salut")
		XCTAssertEqual(draft.verdict, "")
		XCTAssertNil(draft.entry)
		XCTAssertFalse(draft.proposals.isEmpty)
		XCTAssertTrue(draft.proposals.allSatisfy { $0.hasSuffix("★") })
		draft.trigger = "sl★"
		XCTAssertEqual(draft.verdict, Texts.Own.free)
		XCTAssertEqual(draft.entry, Own(trigger: "sl★", output: "salut"))
		draft.trigger = "qzz"
		XCTAssertEqual(draft.verdict, Texts.Own.shorter.with("trigger", "qz"))
		XCTAssertEqual(draft.replaced, [])
		draft.trigger = " bj★ "
		XCTAssertEqual(draft.verdict, Texts.Own.taken.with("text", "bonjour"))
		XCTAssertEqual(draft.replaced, [own[0]])
		draft.trigger = "abcd★"
		XCTAssertEqual(draft.verdict, Texts.Own.longer.with("trigger", "abcd★x"))
		draft.trigger = "  "
		XCTAssertEqual(draft.replaced, [])
		draft.trigger = "ab"
		XCTAssertEqual(draft.entry, Own(trigger: "ab", output: "salut"))
	}

	func testTheAppTakesAnAdditionOnce() throws {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		settings.hotstrings = [Own(trigger: "bj★", output: "bonjour")]
		var added = AddedHotstrings()
		XCTAssertTrue(added.isEmpty)
		XCTAssertFalse(settings.take(added))
		added.add(Own(trigger: "bj★", output: "bien joué"), inPlaceOf: settings.hotstrings, now: 5)
		added.add(Own(trigger: "sl★", output: "salut"), inPlaceOf: [], now: 5)
		added = try JSONDecoder().decode(AddedHotstrings.self, from: JSONEncoder().encode(added))

		// The keyboard writes with them before the app saw them.
		var keyboard = settings
		keyboard.follow(added)
		XCTAssertEqual(keyboard.hotstrings.map(\.output), ["bien joué", "salut"])
		keyboard.follow(added)
		XCTAssertEqual(keyboard.hotstrings.map(\.output), ["bien joué", "salut"], "once each")

		XCTAssertTrue(settings.take(added))
		XCTAssertEqual(settings.hotstrings, keyboard.hotstrings)
		XCTAssertTrue(settings.left(of: added).isEmpty)
		settings.hotstrings = []
		XCTAssertFalse(settings.take(added), "one that was removed stays removed")
		settings.reset()
		settings.follow(added)
		XCTAssertEqual(settings.hotstrings, [])
		settings.replace(by: try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))))
		XCTAssertTrue(settings.left(of: added).isEmpty)

		// A clock put back does not hide the next one.
		added.add(Own(trigger: "tl★", output: "téléphone"), inPlaceOf: [], now: 1)
		XCTAssertTrue(settings.take(added))
		XCTAssertEqual(settings.hotstrings.map(\.trigger), ["tl★"])
	}

	func testATextOfAPageHoldsLines() {
		let text = SearchText(isText: true)
		var said: [String] = []
		text.onChange = { said.append($0) }
		text.onEnter = { XCTFail("Enter begins a line") }
		text.insert("a")
		text.insert("\n")
		text.insert("b")
		XCTAssertEqual(text.text, "a\nb")
		text.move(-1)
		XCTAssertEqual(text.shown(isLive: true), "a\n|b")
		XCTAssertEqual(text.shown(isLive: false), "a\nb")
		text.set("c")
		XCTAssertEqual([text.before, text.after], ["c", ""])
		XCTAssertEqual(said.last, "c")
	}
}
