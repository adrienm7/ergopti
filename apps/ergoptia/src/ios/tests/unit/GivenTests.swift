// apps/ergoptia/src/ios/tests/unit/GivenTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What the widgets ask for, what the keyboard counts for them, and that nothing stays once they are gone.
final class GivenTests: XCTestCase {
	private let now = Date(timeIntervalSince1970: 1_798_700_000)
	private let day = 86_400.0

	private func given(_ needs: Set<Wanted.Need>, _ tally: Tally?, clips: [Clips.Clip] = []) -> Given {
		Given(needs, tally: tally, clips: Given.Clip.all(clips, most: 80), emojis: ["🙂", "👍", "🎉"], learned: 12, most: 2)
	}

	func testAWidgetAsksForWhatItReads() throws {
		let catalog = try Fixtures.widgets()
		func needs(_ widgets: Set<String>) -> Set<Wanted.Need> { Wanted(widgets, catalog: catalog, now: now).needs }
		XCTAssertEqual(needs(["speed_day", "layout", "tip"]), [])
		XCTAssertEqual(needs(["hands", "languages"]), [.keys, .languages])
		XCTAssertEqual(needs(["clips", "emojis", "learned", "keys_heat"]), [.clips, .emojis, .learned, .keys])
		XCTAssertEqual(needs(["keys_heat", "clips"]).counted, [.keys])
	}

	func testAnAskEndsWhenNoWidgetRepeatsIt() throws {
		let wanted = Wanted(["hands"], catalog: try Fixtures.widgets(), now: now)
		XCTAssertFalse(wanted.isOver(now + 6 * day))
		XCTAssertTrue(wanted.isOver(now + 7 * day))
	}

	func testAnAskIsNotWrittenAgainAtEachDrawing() throws {
		let catalog = try Fixtures.widgets()
		let first = Wanted(["hands"], catalog: catalog, now: now)
		XCTAssertFalse(first.isKnown(by: nil))
		XCTAssertTrue(Wanted(["keys_heat"], catalog: catalog, now: now + 60).isKnown(by: first))
		XCTAssertFalse(Wanted(["hands"], catalog: catalog, now: now + 3600).isKnown(by: first))
		XCTAssertFalse(Wanted(["languages"], catalog: catalog, now: now + 60).isKnown(by: first))
		// A clock set back would else keep it silent for years.
		XCTAssertFalse(Wanted(["hands"], catalog: catalog, now: now - day).isKnown(by: first))
	}

	func testOnlyWhatIsAskedForIsCounted() {
		var tally = Tally([.languages], most: 100)
		tally.key("KeyA", of: "ergopti")
		XCTAssertFalse(tally.hasChanged)
		tally.language("fr")
		XCTAssertTrue(tally.hasChanged)
		XCTAssertNil(tally.keys)
		XCTAssertEqual(tally.languages, ["fr": 1])
		var keys = Tally([.keys], most: 100)
		keys.language("fr")
		XCTAssertFalse(keys.hasChanged)
		XCTAssertNil(keys.languages)
	}

	func testTheTotalsAreHalvedBeyondTheirMost() {
		var tally = Tally([.keys], most: 4)
		tally.key("KeyB", of: "ergopti")
		for _ in 0..<5 { tally.key("KeyA", of: "ergopti") }
		XCTAssertEqual(tally.keys, ["ergopti": ["KeyA": 2, "KeyB": 0]])
	}

	/// The keyboard was open while the last widget went: what it counted meanwhile must not come back.
	func testWhatWasCountedMeanwhileIsNotWrittenBack() throws {
		var tally = Tally([.keys, .languages], most: 100)
		tally.key("KeyA", of: "ergopti")
		tally.language("fr")
		XCTAssertNil(given([], tally).tally)
		let some = try XCTUnwrap(given([.languages], tally).tally)
		XCTAssertNil(some.keys)
		XCTAssertEqual(some.languages, ["fr": 1])
		let text = String(decoding: try JSONEncoder().encode(given([.clips], tally)), as: UTF8.self)
		XCTAssertFalse(text.contains("KeyA") || text.contains("fr"))
		// The next opening begins from what was kept.
		XCTAssertEqual(Tally([.keys], before: some, most: 100).keys, [:])
	}

	func testTheTotalsComeBackAsTheyWereWritten() throws {
		var tally = Tally([.keys], most: 100)
		tally.key("KeyA", of: "ergopti")
		let given = given([.keys, .learned, .emojis], tally)
		let read = try JSONDecoder().decode(Given.self, from: JSONEncoder().encode(given))
		XCTAssertEqual(read.tally?.keys, ["ergopti": ["KeyA": 1]])
		XCTAssertEqual(read.tally?.hasChanged, false)
		XCTAssertEqual(read.learned, 12)
		XCTAssertEqual(read.emojis, ["🙂", "👍"])
		XCTAssertNil(read.clips)
	}

	func testOnlyPinnedCopiesThatNobodyMarkedPrivateAreGiven() {
		func clip(_ text: String, isPinned: Bool = true, name: String? = nil, isSensitive: Bool? = nil) -> Clips.Clip {
			var clip = Clips.Clip(text: text, at: 0)
			(clip.isPinned, clip.name, clip.isSensitive) = (isPinned, name, isSensitive)
			return clip
		}
		let clips = [
			clip("loose", isPinned: false), clip("secret", isSensitive: true), clip("\n  1 rue\n2e étage"), clip("0612", name: "Phone"), clip("third"),
			clip(" \n")
		]
		let given = given([.clips], nil, clips: clips).clips
		XCTAssertEqual(given?.map(\.name), ["1 rue", "Phone"])
		XCTAssertEqual(given?.map(\.text), ["\n  1 rue\n2e étage", "0612"])
	}
}
