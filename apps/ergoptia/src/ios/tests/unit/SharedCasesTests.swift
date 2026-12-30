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
		Typist(layout: try Fixtures.layout("ergopti"), hotstrings: hotstrings, spaces: try Fixtures.spaces(), words: nil, wraps: wraps, target: field)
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
}
