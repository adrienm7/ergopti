// apps/ergoptia/src/ios/tests/unit/SharedCasesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The cases that every phone keyboard answers (tests/android/unit of the touch-keyboard package).
final class SharedCasesTests: XCTestCase {
	private func cases(_ name: String) throws -> Data {
		try Data(contentsOf: Fixtures.out.appendingPathComponent("cases").appendingPathComponent("\(name).json"))
	}

	private func typist(_ field: Field, _ hotstrings: Hotstrings = Hotstrings(), wraps: Wraps = Wraps()) throws -> Typist {
		Typist(layout: try Fixtures.layout("ergopti"), hotstrings: hotstrings, spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: nil, wraps: wraps, target: field)
	}

	private struct Tied: Decodable {
		struct Case: Decodable {
			let before, key: String
			let after: String?
		}

		let units: [Case]
	}

	private struct Selections: Decodable {
		struct Case: Decodable { let text, quoted, bare, tidy: String }

		let cases: [Case]
	}

	func testASelectedTextChanges() throws {
		let all = try JSONDecoder().decode(Selections.self, from: cases("selection_vectors")).cases
		XCTAssertGreaterThan(all.count, 12)
		for item in all {
			for (made, expected) in [
				(Selection.quoted(item.text), item.quoted), (Selection.bare(item.text), item.bare), (Selection.tidy(item.text), item.tidy)
			] { XCTAssertTrue(made.isSame(as: expected), "\(item.text): \(made), not \(expected)") }
		}
	}

	func testANoBreakSpaceTiesAUnit() throws {
		let all = try JSONDecoder().decode(Tied.self, from: cases("no_break_vectors"))
		let rules = try Fixtures.rules()
		XCTAssertGreaterThan(all.units.count, 15)
		for item in all.units {
			let made = rules.unit(item.before, item.key).map { String(item.before.dropLast($0.removed.count)) + $0.text }
			XCTAssertEqual(made, item.after, "\(item.key) after \(item.before)")
		}
	}

	private struct Wrapped: Decodable {
		struct Case: Decodable {
			let typed, from: String
			let to: String?
			let on: [String]?
		}

		let cases: [Case]
	}

	/// The text is the one of Android; the selection is not kept, which iOS allows no keyboard.
	func testASignGoesAroundTheSelection() throws {
		let all = try JSONDecoder().decode(Wrapped.self, from: cases("wrap_vectors")).cases
		XCTAssertGreaterThan(all.count, 30)
		let wraps = try Wraps(json: Data(Fixtures.text("wraps.json").utf8))
		let settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		let usual = wraps.groups.filter { settings.flag("wrap_\($0)") }
		XCTAssertFalse(usual.isEmpty)
		for item in all {
			let parts = item.from.components(separatedBy: "¦")
			let field = Field()
			(field.before, field.selected, field.after) = (parts[0], parts[1], parts[2])
			let typist = try typist(field, wraps: wraps)
			typist.options.wraps = item.on.map(Set.init) ?? usual
			typist.type(item.typed)
			let expected = item.to?.replacingOccurrences(of: "¦", with: "") ?? parts[0] + item.typed + parts[2]
			XCTAssertEqual(field.before + field.after, expected, "\(item.typed) over \(item.from)")
		}
	}

	private struct Kept: Decodable {
		struct Case: Decodable {
			let from: String
			let own: [[String]]
			let to: String?
		}

		let cases: [Case]
	}

	/// The hotstrings of the user, as a backup of either phone keeps them.
	func testTheHotstringsOfTheUserComeBack() throws {
		let all = try JSONDecoder().decode(Kept.self, from: cases("own_vectors")).cases
		XCTAssertGreaterThan(all.count, 8)
		for item in all {
			let own = Backup.hotstrings(item.from)
			XCTAssertEqual(own.map { [$0.trigger, $0.output] }, item.own, item.from)
			XCTAssertEqual(Backup.lines(own), item.to ?? item.from, item.from)
		}
	}

	private struct Countries: Decodable {
		struct Case: Decodable { let country, before: String; let next, answer: String? }
		let language: String
		let cases: [Case]
	}

	/// Each word the keyboard writes takes the spelling of the country, two that lost their space included.
	func testEachWordTakesTheSpellingOfTheCountry() throws {
		let all = try JSONDecoder().decode(Countries.self, from: cases("country_vectors"))
		XCTAssertGreaterThan(all.cases.count, 6)
		for item in all.cases {
			let words = try Fixtures.words(offered: [all.language]) { $0["wordsEnglish"] = .text(item.country) }
			words.place(try Fixtures.model(Field(), words).neighbours)
			XCTAssertEqual(words.correct(item.before, next: item.next.map { .word($0) } ?? .open), item.answer, "\(item.country): \(item.before)")
		}
	}

	private struct Offered: Decodable {
		struct Case: Decodable { let typed, word, stands, left: String }

		let cases: [Case]
	}

	func testAnOfferShowsWhatItsKeyAdds() throws {
		let all = try JSONDecoder().decode(Offered.self, from: cases("offer_vectors")).cases
		XCTAssertGreaterThan(all.count, 10)
		for item in all {
			let parts = Tip.split(item.word, typed: item.typed)
			XCTAssertEqual([parts.typed, parts.left], [item.stands, item.left], "\(item.typed) → \(item.word)")
		}
	}

	private struct Rooms: Decodable {
		struct Offers: Decodable { let natural, widths: [Double]; let whole: Set<Int>?; let room, gap: Double }
		struct Name: Decodable { let width, room: Double; let written: Bool }
		let offers: [Offers]
		let names: [Name]
	}

	func testTheLastOffersAndTheLongNamesGiveWay() throws {
		let all = try JSONDecoder().decode(Rooms.self, from: cases("room_vectors"))
		XCTAssertGreaterThan(all.offers.count, 8)
		for item in all.offers {
			XCTAssertEqual(TipWidths.shared(item.natural, whole: item.whole ?? [], width: item.room, gap: item.gap), item.widths, "\(item.natural) in \(item.room)")
		}
		XCTAssertEqual(Set(all.names.map(\.written)).count, 2)
		for item in all.names { XCTAssertEqual(NameRoom.isRead(item.width, in: item.room), item.written, "\(item.width) in \(item.room)") }
	}

	private struct Screens: Decodable {
		struct Case: Decodable {
			let name: String
			let width, height, keys: Double
			let lying, unfolded: Bool
			let on: [String]
			let chosen: [String: Int]
		}

		let cases: [Case]
	}

	/// Which sizes a screen takes, told from its own size alone.
	func testEachScreenTakesItsOwnSizes() throws {
		let all = try JSONDecoder().decode(Screens.self, from: cases("screen_vectors")).cases
		XCTAssertGreaterThan(all.count, 10)
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		for item in all {
			var settings = try Settings(catalog)
			for id in item.on { settings[id] = .flag(true) }
			for (id, size) in item.chosen { settings[id] = .number(size) }
			let screen = Screen(width: item.width, height: item.height)
			XCTAssertEqual(screen.isLying, item.lying, item.name)
			XCTAssertEqual(screen.isUnfolded, item.unfolded, item.name)
			XCTAssertEqual(Sizes(settings, .split, screen: screen).keyHeight, item.keys, item.name)
		}
	}

	/// Opening a foldable makes the keyboard wide, and folding it makes it narrow again.
	func testAFoldedPhoneShowsTheNarrowKeyboard() {
		let (outer, inner) = (Screen(width: 466, height: 678), Screen(width: 951, height: 669))
		XCTAssertEqual(outer.mode(isSplit: true), .narrow)
		XCTAssertEqual(inner.mode(isSplit: true), .split)
		XCTAssertEqual(inner.mode(isSplit: false), .whole)
	}
}
