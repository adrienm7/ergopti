// apps/ergoptia/src/ios/tests/unit/WidgetCasesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What each widget shows for what a phone has stored: the cases the other phone answers too (widget_vectors.json).
final class WidgetCasesTests: XCTestCase {
	private struct Store: Decodable {
		let now, layout: String
		let on: Bool?
		let weekStart: Int?
		let days: [String: [Int]]?
		let hours: [String: [Int: [Int]]]?
		let keys: [String: [String: Int]]?
		let languages: [String: Int]?
	}

	private struct Choices: Decodable {
		let metric: String?
		let period, goal: Int?
		let streak: String?
	}

	private struct Case: Decodable {
		let store, widget: String
		let options: Choices
	}

	private struct Look: Decodable {
		let name: String
		let back, top, key, ink, accent: Tone
		let transparency: Int
	}

	private struct DayCase: Decodable {
		let date: String
		let day: Int
	}

	private struct File: Decodable {
		let stores: [String: Store]
		let cases: [Case]
		let tones: [Look]
		let days_since_1970: [DayCase]
	}

	/// How far a channel may be: one system rounds sooner than the other.
	private static let near = 2

	private static let file = Fixtures.out.appendingPathComponent("cases/widget_vectors.json")

	private func file() throws -> File { try JSONDecoder().decode(File.self, from: Data(contentsOf: WidgetCasesTests.file)) }

	/// What a list of the file expects, in its order.
	private func expected(_ list: String) throws -> [NSDictionary] {
		let file = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: WidgetCasesTests.file)) as? [String: Any])
		return try XCTUnwrap(file[list] as? [[String: Any]]).map { try XCTUnwrap($0["expect"] as? NSDictionary) }
	}

	private func day(_ numbers: [Int]) throws -> Statistics.Day {
		// An earlier version wrote the first five.
		try Statistics.Day(numbers: numbers + [Int](repeating: 0, count: max(0, 8 - numbers.count)))
	}

	private func figures(_ store: Store, _ catalog: WidgetCatalog) throws -> Figures {
		var statistics = Statistics()
		statistics.days = try (store.days ?? [:]).mapValues(day)
		statistics.hours = try (store.hours ?? [:]).mapValues { try $0.mapValues(day) }
		return Figures(
			statistics, today: String(store.now.prefix(10)), weekStart: store.weekStart ?? 1, keys: store.keys?[store.layout] ?? [:],
			languages: store.languages ?? [:], catalog: catalog)
	}

	/// Without the names whose value is null: Swift leaves out what is not known.
	private func known(_ answer: NSDictionary) -> NSDictionary { NSDictionary(dictionary: (answer as! [String: Any]).filter { !($0.value is NSNull) }) }

	func testEveryCase() throws {
		let (file, expected, catalog) = (try file(), try expected("cases"), try Fixtures.widgets())
		var answered = 0
		for (one, expected) in zip(file.cases, expected) {
			let store = try XCTUnwrap(file.stores[one.store])
			// iOS tells no keyboard which application it writes in; and what is turned off is ToldTests' own.
			if one.widget == "apps" || store.on == false { continue }
			var choice = WidgetChoice(one.widget)
			if let metric = one.options.metric { choice.metric = try XCTUnwrap(.init(rawValue: metric)) }
			if let streak = one.options.streak { choice.streak = try XCTUnwrap(.init(rawValue: streak)) }
			choice.period = one.options.period ?? choice.period
			choice.goal = one.options.goal ?? choice.goal
			let answer = try figures(store, catalog).answer(choice)
			var found: [String: Any] = ["state": answer == nil ? "empty" : "ready"]
			if let answer {
				let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(answer))
				found.merge(try XCTUnwrap(json as? [String: Any])) { $1 }
			}
			XCTAssertEqual(known(NSDictionary(dictionary: found)), known(expected), "\(one)")
			answered += 1
		}
		XCTAssertGreaterThan(answered, 70)
	}

	func testEveryColor() throws {
		let (looks, expected, catalog) = (try file().tones, try expected("tones"), try Fixtures.widgets())
		XCTAssertGreaterThan(looks.count, 9)
		for (look, expected) in zip(looks, expected) {
			let theme = ThemeTones(top: look.top, back: look.back, key: look.key, ink: look.ink, accent: look.accent)
			let tones = WidgetTones(theme, transparency: look.transparency, catalog: catalog)
			XCTAssertEqual(tones.opacity, expected["opacity"] as? Int, "\(look)")
			let found: [String: Tone] = [
				"top": tones.top, "back": tones.back, "tile": tones.tile, "track": tones.track, "ink": tones.ink, "dim": tones.dim,
				"accentText": tones.accentText, "accent": tones.accent, "warm": tones.warm
			]
			XCTAssertEqual(Set(found.keys), Set(expected.allKeys.map { $0 as! String }).subtracting(["opacity"]))
			for (name, tone) in found {
				let wanted = try XCTUnwrap(Tone(hex: String((expected[name] as! String).dropFirst())))
				let far = [(tone.red, wanted.red), (tone.green, wanted.green), (tone.blue, wanted.blue)].map { abs($0 - $1) * 255 }.max()!
				XCTAssertLessThanOrEqual(Int(far.rounded()), WidgetCasesTests.near, "\(look.name) \(look.transparency) \(name): \(tone.hex), not \(wanted.hex)")
			}
		}
	}

	func testEveryDayNumber() throws {
		let days = try file().days_since_1970
		XCTAssertGreaterThan(days.count, 2)
		for one in days {
			XCTAssertEqual(DayNumber.of(one.date), one.day)
			XCTAssertEqual(DayNumber.name(one.day), one.date)
		}
	}
}
