// apps/ergoptia/src/ios/tests/unit/NoticesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// When a notification is due: the cases both phones replay.
final class NoticesTests: XCTestCase {
	private struct Vectors: Decodable {
		struct Choice: Decodable {
			let hour: Int
			let days: String
		}

		struct Due: Decodable, Equatable {
			let id, at, title, text: String
		}

		struct Plan: Decodable {
			let name, now: String
			let most: Int
			let on: [String: Choice]
			let sent: [String: String]
			let facts: [[String: Fact]]
			let due: [Due]
		}

		/// A number or a text.
		struct Fact: Decodable {
			let value: Notices.Fact

			init(from decoder: Decoder) throws {
				let one = try decoder.singleValueContainer()
				if let number = try? one.decode(Int.self) { value = .number(number) } else { value = .text(try one.decode(String.self)) }
			}
		}

		let plans: [Plan]
	}

	private func notices() throws -> Notices { try Notices(json: Data(Fixtures.text("notices.json").utf8)) }

	private var format: DateFormatter {
		let format = DateFormatter()
		format.calendar = Notices.calendar
		format.locale = Locale(identifier: "en_US_POSIX")
		format.dateFormat = "yyyy-MM-dd'T'HH:mm"
		return format
	}

	func testEachComesWhenTheSharedCasesSay() throws {
		let vectors = try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/notice_vectors.json")))
		XCTAssertFalse(vectors.plans.isEmpty)
		let (notices, format) = (try notices(), format)
		for plan in vectors.plans {
			let found = notices.plan(
				plan.facts.map { $0.mapValues(\.value) }, on: plan.on.mapValues { Notices.Choice(hour: $0.hour, days: $0.days) },
				sent: plan.sent.mapValues { format.date(from: $0 + "T12:00")! }, most: plan.most, now: format.date(from: plan.now)!)
			XCTAssertEqual(
				found.map { Vectors.Due(id: $0.id, at: format.string(from: $0.at), title: $0.title, text: $0.text) }, plan.due, plan.name)
		}
	}

	func testTheFactsOfEachDay() throws {
		let (notices, now) = (try notices(), format.date(from: "2026-12-29T09:00")!)
		let tricks = Notices.tricks(try Fixtures.hotstrings(Fixtures.usualFamilies()))
		XCTAssertFalse(tricks.isEmpty)
		XCTAssertFalse(tricks.contains { $0.output.contains("\n") })
		let facts = notices.facts(saved: format.date(from: "2026-12-26T23:00")!, newWords: 4, tricks: tricks, now: now)
		XCTAssertEqual(facts.count, notices.days)
		XCTAssertEqual(facts[0]["backupAge"], .number(3))
		XCTAssertEqual(facts[1]["backupAge"], .number(4), "each day after is older")
		XCTAssertEqual(facts[0]["newWords"], .number(4))
		XCTAssertNotEqual(facts[0]["trigger"], facts[1]["trigger"], "another one each day")
		XCTAssertNil(notices.facts(saved: now, newWords: 0, tricks: [], now: now)[0]["trick"])
	}

	func testEachDayHasAnotherOne() throws {
		let notices = try notices()
		let first = format.date(from: "2026-12-29T23:30")!
		let picked = (0..<7).map { notices.pick(first.addingTimeInterval(Double($0) * 86_400), of: 1000) }
		XCTAssertEqual(Set(picked).count, 7)
		XCTAssertEqual(picked[0], 20816 * 7919 % 1000, "the days since 1970, as Android counts them")
	}

	func testWhatTheNotificationsRememberComesBack() throws {
		let before = Date()
		var noticed = Noticed()
		XCTAssertGreaterThanOrEqual(noticed.saved, before, "the first day of the app stands for the last backup")
		XCTAssertEqual(noticed.words, 0)
		XCTAssertTrue(noticed.planned.isEmpty)
		(noticed.saved, noticed.words, noticed.planned) = (Date(timeIntervalSince1970: 60), 3, ["noticeTrick": [Date(timeIntervalSince1970: 90)]])
		let back = try JSONDecoder().decode(Noticed.self, from: JSONEncoder().encode(noticed))
		XCTAssertEqual(back.saved, noticed.saved)
		XCTAssertEqual(back.words, 3)
		XCTAssertEqual(back.planned, noticed.planned)
	}
}
