// apps/ergoptia/src/ios/tests/unit/DatesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The hotstrings that write today's date, on the cases of the computers and of Android.
final class DatesTests: XCTestCase {
	private struct Cases: Decodable {
		struct One: Decodable {
			let day: [Int]
			let before: String
			let after: String?
		}
		let cases: [One]
	}

	private func dates() throws -> Dates { try Dates(json: Data(Fixtures.text("dates.json").utf8)) }

	private static func day(_ parts: [Int]) throws -> DateComponents {
		let calendar = Calendar(identifier: .gregorian)
		let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)))
		return calendar.dateComponents([.year, .month, .day, .weekday], from: noon)
	}

	private static func written(_ edit: Hotstrings.Edit?, over before: String) -> String? {
		edit.map { String(decoding: before.utf16.dropLast($0.remove), as: UTF16.self) + $0.insert }
	}

	func testEveryCaseOfTheComputers() throws {
		let url = Fixtures.corpus.appendingPathComponent("dynamic_hotstrings/date_vectors.json")
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url)).cases
		XCTAssertFalse(cases.isEmpty)
		let dates = try dates()
		for one in cases {
			let edit = dates.match(one.before, Hotstrings.magic, on: try DatesTests.day(one.day))
			XCTAssertEqual(DatesTests.written(edit, over: one.before), one.after, one.before)
		}
	}

	/// The keyboard writes the capital that opens a sentence by itself: the date is still asked for.
	func testACapitalAsksForTheDateTooAndOnlyTheStarDoes() throws {
		let day = try DatesTests.day([2026, 12, 27])
		XCTAssertEqual(
			try dates().match("Date", Hotstrings.magic, on: day), Hotstrings.Edit(remove: 4, insert: "dimanche 27 décembre 2026", restore: "Date"))
		XCTAssertNil(try dates().match("date", " ", on: day))
	}

	// ======= In the keyboard =======

	/// A keyboard with the families of these settings, on the 27th of December 2026.
	private func typist(_ field: Field, _ change: (inout Settings) -> Void) throws -> Typist {
		var settings = try Fixtures.settings()
		change(&settings)
		let hotstrings = Hotstrings()
		try Carried(folder: Fixtures.resources).fill(hotstrings, settings)
		let day = try DatesTests.day([2026, 12, 27])
		hotstrings.today = { day }
		return try Fixtures.model(field, nil, hotstrings: hotstrings).typist
	}

	private func write(_ typist: Typist, _ text: String) { for sign in text { typist.type(String(sign)) } }

	func testOffUntilAskedThenTyped() throws {
		let field = Field()
		write(try typist(field) { _ in }, "td★")
		XCTAssertFalse(field.before.contains("2026"), field.before)
		field.before = ""
		let typist = try typist(field) { $0.set(family: "dates", true) }
		write(typist, "le td")
		XCTAssertTrue(typist.isStarReady, "the star shows that it writes something")
		write(typist, "★")
		XCTAssertTrue(field.before.hasPrefix("le 2026_12_27"), field.before)
		// Just after, Backspace gives back what was typed.
		while field.before.hasSuffix(" ") { typist.back() }
		typist.back()
		XCTAssertEqual(field.before, "le td")
		field.before = ""
		write(typist, "update★")
		XCTAssertFalse(field.before.contains("2026"), field.before)
	}

	func testTheHotstringsOfTheUserComeFirst() throws {
		let field = Field()
		let typist = try typist(field) {
			$0.set(family: "dates", true)
			$0.hotstrings = [.init(trigger: "td★", output: "todo")]
		}
		write(typist, "td★")
		XCTAssertTrue(field.before.hasPrefix("todo"), field.before)
	}

	/// The clock is read when the star is typed: midnight may pass over an open keyboard.
	func testTheDayIsThatOfTheClock() throws {
		let hotstrings = Hotstrings()
		hotstrings.dates = try dates()
		let (before, edit, after) = (hotstrings.today(), hotstrings.match("td", Hotstrings.magic), hotstrings.today())
		let days = try [before, after].map { try dates().match("td", Hotstrings.magic, on: $0) }
		XCTAssertTrue(days.contains(edit))
	}

	/// They are one more family of the settings, under the name Android gives them in a file of settings.
	func testTheSettingsShowThemAndAndroidReadsTheChoice() throws {
		let family = try XCTUnwrap(Fixtures.families().last)
		XCTAssertEqual(family.id, Dates.family)
		XCTAssertEqual(family.name, "Dates avec ★")
		XCTAssertFalse(family.on)
		var settings = try Fixtures.settings()
		settings.set(family: family.id, true)
		let file = try Backup.write(settings, layouts: [:])
		let json = try XCTUnwrap(JSONSerialization.jsonObject(with: file) as? [String: Any])
		let switches = try XCTUnwrap(json["booleans"] as? [String: Bool])
		XCTAssertEqual(switches["dates"], true)
		XCTAssertNil(switches["family_dates"])
		let back = try Backup(file, usual: Fixtures.settings()) { _ in true }
		XCTAssertTrue(back.settings.isOn(family))
		XCTAssertEqual(back.left, 0)
	}
}
