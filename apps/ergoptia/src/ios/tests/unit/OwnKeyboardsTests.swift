// apps/ergoptia/src/ios/tests/unit/OwnKeyboardsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The keyboards of a user, by the cases both phones replay (keyboards_vectors.json, which says how each line reads).
final class OwnKeyboardsTests: XCTestCase {
	private struct Cases: Decodable {
		struct Text: Decodable { let text: String; let list: [String]? }
		struct Step: Decodable {
			let from: [String]
			let now, act: String
			let id, layout, then: String?
			let languages: [String]?
			let place: Int?
			let to: [String]?
		}
		struct Used: Decodable { let list: [String]; let now, app, id, layout: String }
		struct Title: Decodable { let keyboard, layout, shown, said: String; let names: [String] }
		struct Above: Decodable { let list: [String]; let now: String; let rows: Int; let shown: [String]; let all: Bool }
		struct Over: Decodable { let up: Double; let rows: Int; let row: Int? }
		struct Accents: Decodable { let languages: [String]; let usual, first: String }
		struct Serves: Decodable { let language: String; let languages: [String]?; let serves: Bool }
		struct Inputs: Decodable { let keyboard: String; let inputs: [String] }

		let texts: [Text]
		let steps: [Step]
		let used: [Used]
		let titles: [Title]
		let above: [Above]
		let over: [Over]
		let languages: [OwnKeyboards.Rules.Language]
		let inputs: [Inputs]
		let accents: [Accents]
		let serves: [Serves]
	}

	private func cases() throws -> Cases {
		try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/keyboards_vectors.json")))
	}

	private func rules() throws -> OwnKeyboards.Rules { try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)).keyboards }

	private func one(_ line: String) -> OwnKeyboards.Keyboard {
		let fields = line.split(separator: " ", maxSplits: 3).map(String.init)
		return .init(
			id: fields[0], layout: fields[1], languages: fields[2] == "-" ? [] : fields[2].split(separator: "+").map(String.init),
			name: fields.count < 4 ? nil : fields[3])
	}

	private func line(_ one: OwnKeyboards.Keyboard) -> String {
		([one.id, one.layout, one.languages.isEmpty ? "-" : one.languages.joined(separator: "+")] + [one.name].compactMap { $0 })
			.joined(separator: " ")
	}

	/// Written then read, so that each case also tries what is stored.
	private func list(_ lines: [String]) throws -> OwnKeyboards {
		let written = String(decoding: try JSONEncoder().encode(lines.map(one)), as: UTF8.self)
		return try OwnKeyboards(text: OwnKeyboards(text: written, rules()).text(), rules())
	}

	func testWhatIsStoredIsReadOrRefused() throws {
		let all = try cases().texts
		XCTAssertGreaterThanOrEqual(all.count, 15)
		for item in all { XCTAssertEqual(try? OwnKeyboards(text: item.text, rules()).all.map(line), item.list, item.text) }
	}

	func testTheListChangesOneActAtATime() throws {
		let (all, rules) = (try cases().steps, try rules())
		XCTAssertGreaterThanOrEqual(all.count, 16)
		for step in all {
			var (list, now) = (try list(step.from), step.now)
			switch step.act {
			// What is refused is asked first: the keyboard would stop.
			case "add" where step.to == nil: XCTAssertTrue(list.isFull(rules))
			case "remove" where step.to == nil: XCTAssertEqual(list.all.count, 1)
			case "next": now = list.keyboard(1, after: now).id
			case "previous": now = list.keyboard(-1, after: now).id
			case "add": list.add(layout: step.layout!, languages: step.languages!, rules)
			case "copy": list.copy(step.id!, rules)
			case "remove": now = list.remove(step.id!, now: now)
			case "move": list.move(step.id!, to: step.place!)
			case "change": list.change(.init(id: step.id!, layout: step.layout!, languages: step.languages!))
			default: XCTFail(step.act)
			}
			guard let to = step.to else { continue }
			XCTAssertEqual(list.all.map(line), to, "\(step)")
			XCTAssertEqual(now, step.then, "\(step)")
		}
	}

	func testAFieldGetsTheKeyboardOfItsApplication() throws {
		let all = try cases().used
		XCTAssertGreaterThanOrEqual(all.count, 5)
		for item in all {
			let used = try list(item.list).used(item.now, app: item.app, rules())
			XCTAssertEqual([used.keyboard.id, used.layout], [item.id, item.layout], "\(item)")
		}
	}

	func testAKeyboardIsShownAndSaid() throws {
		let all = try cases().titles
		XCTAssertGreaterThanOrEqual(all.count, 3)
		for item in all {
			XCTAssertEqual(one(item.keyboard).title(layout: item.layout), item.shown)
			XCTAssertEqual(one(item.keyboard).said(layout: item.layout, languages: item.names), item.said)
		}
	}

	func testAHeldSpaceBarShowsThemAndAFingerTakesOne() throws {
		let (all, rules) = (try cases(), try rules())
		XCTAssertGreaterThanOrEqual(all.above.count, 6)
		for item in all.above {
			let above = try list(item.list).above(item.now, rows: item.rows)
			XCTAssertEqual(above.shown.map(\.id), item.shown, "\(item)")
			XCTAssertEqual(above.hasAll, item.all, "\(item)")
		}
		XCTAssertGreaterThanOrEqual(all.over.count, 8)
		for item in all.over { XCTAssertEqual(OwnKeyboards.row(up: item.up, rows: item.rows, rules), item.row, "\(item)") }
	}

	func testWhatIsOfALanguageFollowsTheKeyboard() throws {
		let (all, rules) = (try cases(), try rules())
		func keyboard(_ languages: [String]) -> OwnKeyboards.Keyboard { .init(id: "k1", layout: "x", languages: languages) }
		XCTAssertGreaterThanOrEqual(all.accents.count, 7)
		for item in all.accents { XCTAssertEqual(keyboard(item.languages).accents(item.usual, rules.languages), item.first, "\(item)") }
		XCTAssertGreaterThanOrEqual(all.serves.count, 5)
		// Without languages there is no list, and everything is of use: the settings answer before a keyboard is asked.
		for item in all.serves {
			guard let languages = item.languages else { XCTAssertTrue(item.serves); continue }
			XCTAssertEqual(keyboard(languages).serves(item.language), item.serves, "\(item)")
		}
	}

	func testALanguageMayNeedAWayToWriteOfItsOwn() throws {
		let all = try cases()
		XCTAssertGreaterThanOrEqual(all.inputs.count, 6)
		for item in all.inputs { XCTAssertEqual(one(item.keyboard).inputs(all.languages), item.inputs, item.keyboard) }
	}
}
