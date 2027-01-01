// apps/ergoptia/src/ios/tests/unit/PersonalTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The layouts made from another one, by the cases both phones replay (personal_layouts_vectors.json, which says how each
/// line reads).
final class PersonalTests: XCTestCase {
	private struct Cases: Decodable {
		struct Name: Decodable { let name: String; let taken: [String]; let gives: String }
		struct Changed: Decodable { let original, now: Layout.Changes; let keys: [String] }
		struct Then: Decodable { let layout: String; let recent, keyboards: [String]; let apps: [String: String]; let held: [String: [String: String]] }
		struct Moved: Decodable {
			let why, layout: String
			let recent, keyboards: [String]
			let apps: [String: String]
			let own: [String: Layout.Changes]
			let held: [String: [String: String]]
			let made: [String]
			let keys: [String: Layout.Changes]
			let then: Then
		}
		struct Back: Decodable { let from: String?; let there: [String]; let gives: String }

		let names: [Name]
		let changed: [Changed]
		let moved: [Moved]
		let back: [Back]
	}

	private static let least = 20

	private func cases() throws -> Cases { try JSONDecoder().decode(Cases.self, from: Fixtures.cases("personal_layouts_vectors.json")) }

	private func settings() throws -> Settings { try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))) }

	private func isIn(_ names: [String]) -> (String) -> Bool { { name in names.contains { $0.caseInsensitiveCompare(name) == .orderedSame } } }

	private func layout(_ rows: Layout.Changes) throws -> Layout {
		try Layout(id: "a", json: JSONSerialization.data(withJSONObject: [
			"name": "A", "rows": rows.mapValues { $0.map { $0 as Any? ?? NSNull() } }, "dead": [String: String]()
		]))
	}

	func testIsCalledAfterItsOriginal() throws {
		let all = try cases().names
		XCTAssertGreaterThanOrEqual(all.count, 5)
		for item in all { XCTAssertEqual(Personal.name(item.name, isTaken: isIn(item.taken)), item.gives) }
	}

	func testKnowsTheKeysThatChanged() throws {
		let all = try cases().changed
		XCTAssertGreaterThanOrEqual(all.count, 5)
		for item in all { XCTAssertEqual(try Personal.changed(layout(item.now), from: layout(item.original)), Set(item.keys)) }
	}

	func testARemovedOneGivesBackItsOriginal() throws {
		let all = try cases().back
		XCTAssertGreaterThanOrEqual(all.count, 5)
		for item in all { XCTAssertEqual(Personal.back(from: item.from, isThere: item.there.contains), item.gives) }
	}

	/// Nothing of what the versions before changed is lost, wherever the layout was used.
	func testTheChangesOfBeforeBecomeLayouts() throws {
		let all = try cases().moved
		XCTAssertGreaterThanOrEqual(all.count, 7)
		for item in all {
			var before = try settings()
			before.saved.recent = item.recent
			before.saved.layout = item.layout
			let list = item.keyboards.enumerated().map { OwnKeyboards.Keyboard(id: "k\($0 + 1)", layout: $1, languages: ["fr"], name: nil) }
			if !list.isEmpty { XCTAssertTrue(before.take(keyboards: String(decoding: try JSONEncoder().encode(list), as: UTF8.self)), item.why) }
			before.saved.keyboard = list.first { $0.layout == item.layout }?.id
			before.saved.foreign = item.apps.isEmpty ? nil : Dictionary(uniqueKeysWithValues: item.apps.map { ("\($0).layout", .text($1)) })
			for (id, keys) in item.own { for (code, values) in keys { before.change(code, of: id, to: values) } }
			for (id, signs) in item.held { before.hold(signs, of: id) }
			let moved = try Personal.moved(before, own: [:], names: [], least: PersonalTests.least) { id in
				id.hasPrefix("gone") ? nil : try Fixtures.layout(id)
			}
			let (after, files) = (moved?.settings ?? before, moved?.layouts ?? [:])
			let made = try files.mapValues { try Layout(id: "own", json: $0) }
			XCTAssertEqual(made.map { "\($0) \($1.from ?? "-")" }.sorted(), item.made, item.why)
			for (id, layout) in made {
				let original = try Fixtures.layout(XCTUnwrap(layout.from))
				XCTAssertEqual(layout.name, "\(original.name) (personnalisée)", item.why)
				XCTAssertEqual(layout.rows, original.changed(item.keys[id] ?? [:]).rows, item.why)
				XCTAssertEqual(try after.ownKeys(XCTUnwrap(layout.from)), [:], item.why)
			}
			XCTAssertEqual(after.layout, item.then.layout, item.why)
			XCTAssertEqual(after.recentLayouts, item.then.recent, item.why)
			XCTAssertEqual(after.hasKeyboards ? after.keyboards.all.map(\.layout) : [], item.then.keyboards, item.why)
			XCTAssertEqual(after.saved.held?.filter { !$0.value.isEmpty } ?? [:], item.then.held, item.why)
			for (app, layout) in item.then.apps { XCTAssertEqual(after.saved.foreign?["\(app).layout"], .text(layout), item.why) }
		}
	}

	/// The keys changed over a layout of the user go in its file, and its long presses stay beside it.
	func testAChangedLayoutOfTheUserKeepsItsFile() throws {
		let file = try OwnLayout(copy: Fixtures.layout("azerty"), named: "Une", from: nil, held: [:], least: PersonalTests.least).json
		var before = try settings()
		before.layout = "own-une"
		before.hold(["KeyA": "à"], of: "own-une")
		func moved() throws -> Personal.Moved? {
			try Personal.moved(before, own: ["own-une": file], names: ["Une"], least: PersonalTests.least) { try Layout(id: $0, json: file) }
		}
		XCTAssertNil(try moved())
		before.change("KeyB", of: "own-une", to: ["ß", nil, "€", nil])
		let after = try XCTUnwrap(moved())
		XCTAssertEqual(after.settings.layout, "own-une")
		XCTAssertEqual(after.settings.held("own-une"), ["KeyA": "à"])
		XCTAssertEqual(after.settings.ownKeys("own-une"), [:])
		XCTAssertEqual(try Layout(id: "own-une", json: XCTUnwrap(after.layouts["own-une"])).rows["KeyB"], ["ß", nil, "€", nil])
	}

	/// Boards of big keys have no key to change: nothing is made from them.
	func testABoardOfBigKeysStaysAsItIs() throws {
		var before = try settings()
		before.hold(["KeyA": "à"], of: "board-braille")
		XCTAssertNil(try Personal.moved(before, own: [:], names: [], least: PersonalTests.least) { try Fixtures.layout($0) })
	}

	func testAKeyChangesThenComesBack() throws {
		let azerty = try Fixtures.layout("azerty")
		let own = try OwnLayout(copy: azerty, named: "Une", from: "azerty", held: [:], least: PersonalTests.least)
		let changed = try Personal.file(own.json, changing: "KeyB", to: ["ß", nil, "€", nil])
		let read = try Layout(id: "own-une", json: changed)
		XCTAssertEqual(read.from, "azerty")
		XCTAssertEqual(read.written["from"] as? String, "azerty", "the page of the Lab gives it back")
		XCTAssertEqual(Personal.changed(read, from: azerty), ["KeyB"])
		let back = try Personal.file(changed, changing: "KeyB", to: azerty.rows["KeyB"])
		XCTAssertEqual(try Layout(id: "a", json: back).rows, azerty.rows)
		XCTAssertNil(try Layout(id: "a", json: Personal.file(changed, changing: "KeyB", to: nil)).rows["KeyB"])
		XCTAssertEqual(try Layout(id: "a", json: Personal.file(changed, asIn: azerty)).rows, azerty.rows)
		XCTAssertEqual(try Layout(id: "a", json: Personal.file(changed, asIn: azerty)).name, "Une")
	}
}
