// apps/ergoptia/src/ios/tests/unit/StatisticsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class StatisticsTests: XCTestCase {
	/// A clock the tests move by hand.
	private final class Clock {
		var now = 1_717_236_000_000.0
	}

	private let clock = Clock()

	private func rules() throws -> StatisticsRules { try StatisticsRules(json: Data(Fixtures.text("statistics.json").utf8)) }

	private func counter(_ statistics: Statistics = Statistics()) throws -> TypingCounter {
		let counter = TypingCounter(statistics, rules: try rules()) { [clock] in clock.now }
		counter.listens = true
		return counter
	}

	private func today(_ counter: TypingCounter) -> Statistics.Day {
		counter.statistics.sum(days: 1, until: Date(timeIntervalSince1970: clock.now / 1000))
	}

	// ======= The definitions of the computers =======

	private struct Words: Decodable {
		struct Case: Decodable {
			let id: String
			let chars: Int
			let ms, wpm: Double
			let chars_per_word: Double?
		}

		let chars_per_word: Double
		let vectors: [Case]
	}

	func testAWordIsThatOfTheComputers() throws {
		let all = try JSONDecoder().decode(Words.self, from: Data(contentsOf: Fixtures.corpus.appendingPathComponent("keystats/wpm_vectors.json")))
		XCTAssertEqual(Statistics.wordLength, all.chars_per_word)
		XCTAssertFalse(all.vectors.isEmpty)
		for item in all.vectors {
			let found = Statistics.speed(
				characters: item.chars, milliseconds: item.ms, wordLength: item.chars_per_word ?? Statistics.wordLength)
			XCTAssertEqual(found, item.wpm, accuracy: 0.001, item.id)
		}
	}

	private struct Batches: Decodable {
		struct Key: Decodable {
			struct Meta: Decodable {
				/// Whether the keyboard wrote it by itself.
				let s: Bool?
				let st: String?
			}

			let char: String
			let delay: Double
			let meta: Meta
		}

		struct Batch: Decodable {
			let type: String
			let events: [Key]?
		}

		struct Expected: Decodable {
			let app_day: [String: [String: Int]]?
			let errors_bs_total: Int?
		}

		struct Case: Decodable {
			let id: String
			let events: [Batch]
			let expected: Expected
		}

		let vectors: [Case]
	}

	/// The numbers of a day, for the keys the computers replay: only typing, whose totals the case tells.
	func testADayIsThatOfTheComputers() throws {
		let all = try JSONDecoder().decode(
			Batches.self, from: Data(contentsOf: Fixtures.corpus.appendingPathComponent("keystats/aggregation_vectors.json"))
		).vectors
		var replayed = 0
		for item in all where item.events.allSatisfy({ $0.type == "typing" }) {
			let keys = item.events.flatMap { $0.events ?? [] }
			let totals = item.expected.app_day?.values.first ?? [:]
			if totals.isEmpty && item.expected.errors_bs_total == nil { continue }
			let counter = try counter()
			// The first delay of a case is that from a key before it, which a new counter has not heard.
			var time = -(keys.first { $0.meta.s != true }?.delay ?? 0)
			for key in keys {
				let isErased = key.char == "[BS]"
				guard key.meta.s == true else {
					clock.now += key.delay
					counter.key(erases: isErased)
					continue
				}
				counter.wrote(isErased ? 0 : 1, over: isErased ? 1 : 0, by: .hotstring)
			}
			time += Double(totals["time_ms"] ?? 0)
			let day = today(counter)
			if let expected = totals["chars"] { XCTAssertEqual(day.keys, expected, item.id) }
			if totals["time_ms"] != nil { XCTAssertEqual(Double(day.time), time, item.id) }
			let produced = (totals["hs_chars"] ?? 0) + (totals["llm_chars"] ?? 0)
			if produced > 0 { XCTAssertEqual(day.produced, produced, item.id) }
			if let expected = totals["hs_input_chars"] { XCTAssertEqual(day.replaced, expected, item.id) }
			if let expected = item.expected.errors_bs_total { XCTAssertEqual(day.errors, expected, item.id) }
			replayed += 1
		}
		XCTAssertGreaterThan(replayed, 6)
	}

	private struct Moments: Decodable {
		struct Step: Decodable {
			let at: Double
			let typed, produced, deletes: Int?
		}

		struct Case: Decodable {
			let id: String
			let steps: [Step]
			let read_at: Double
			let wpm: Int
		}

		let cases: [Case]
	}

	func testTheSpeedOfTheMomentIsThatOfTheComputers() throws {
		let file = Fixtures.out.appendingPathComponent("cases/live_wpm_produced_text_vectors.json")
		let all = try JSONDecoder().decode(Moments.self, from: Data(contentsOf: file)).cases
		XCTAssertFalse(all.isEmpty)
		for item in all {
			let counter = try counter()
			let start = clock.now
			for step in item.steps {
				clock.now = start + step.at
				for _ in 0..<(step.typed ?? 0) { counter.key() }
				if let produced = step.produced { counter.wrote(produced, over: step.deletes ?? 0, by: .hotstring) }
			}
			clock.now = start + item.read_at
			XCTAssertEqual(counter.speed, item.wpm, item.id)
		}
	}

	// ======= The counter =======

	func testTheSpeedEndsWithASilence() throws {
		let counter = try counter()
		for _ in 0..<10 {
			clock.now += 200
			counter.key()
		}
		XCTAssertEqual(counter.speed, 60, "ten characters over the least time")
		clock.now += counter.idleSeconds * 1000
		XCTAssertGreaterThan(counter.speed, 0)
		clock.now += 1
		XCTAssertEqual(counter.speed, 0)
	}

	func testAPrivateFieldIsNeverCounted() throws {
		let counter = try counter()
		counter.key()
		clock.now += 100
		counter.listens = false
		counter.key()
		counter.key(erases: true)
		counter.wrote(12, over: 3, by: .hotstring)
		XCTAssertEqual(counter.speed, 0)
		clock.now += 900
		counter.listens = true
		counter.key()
		let day = today(counter)
		XCTAssertEqual([day.keys, day.errors, day.time, day.produced, day.replaced], [2, 0, 0, 0, 0], "nor the time spent there")
	}

	func testEachDayHasItsNumbersAndTheOldOnesGo() throws {
		var old = Statistics()
		for (name, keys) in [("2022-01-01", 1), ("2024-05-28", 10), ("2024-05-20", 100)] {
			old.days[name] = Statistics.Day()
			old.days[name]!.keys = keys
		}
		clock.now = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2024, month: 6, day: 1, hour: 23, minute: 59, second: 59).date!
			.timeIntervalSince1970 * 1000
		let counter = try counter(old)
		counter.key()
		clock.now += 1500
		counter.key()
		XCTAssertEqual(counter.statistics.days["2024-06-01"]?.keys, 1)
		XCTAssertEqual(counter.statistics.days["2024-06-02"]?.keys, 1)
		let now = Date(timeIntervalSince1970: clock.now / 1000)
		XCTAssertEqual([1, 7, 30].map { counter.statistics.sum(days: $0, until: now).keys }, [1, 12, 112])
		XCTAssertTrue(counter.hasChanged)
		XCTAssertNil(counter.saved().days["2022-01-01"])
		XCTAssertFalse(counter.hasChanged)
		XCTAssertEqual(counter.statistics.days.count, 4)
	}

	func testAClockSetBackCountsNoTime() throws {
		let counter = try counter()
		counter.key()
		clock.now -= 60_000
		counter.key()
		XCTAssertEqual(today(counter).time, 0)
	}

	// ======= The keys =======

	private func model(_ field: Field, _ change: (inout Settings) -> Void = { _ in }) throws -> (KeyboardModel, TypingCounter) {
		let model = try Fixtures.model(field, Fixtures.words(), change)
		let counter = try counter()
		model.typist.counter = counter
		model.start(.text)
		return (model, counter)
	}

	private func type(_ text: String, _ model: KeyboardModel) {
		for character in text {
			clock.now += 100
			model.typist.type(String(character))
		}
	}

	/// What the page holds is what is counted: the keys, and what the keyboard wrote less what it took away.
	private func check(_ field: Field, _ counter: TypingCounter, keys: Int, _ message: String, line: UInt = #line) {
		let day = today(counter)
		XCTAssertEqual(day.keys, keys, message, line: line)
		XCTAssertEqual(day.keys + day.produced - day.replaced, field.before.unicodeScalars.count, message, line: line)
	}

	func testAHotstringACorrectionAndAnOfferCountTheirText() throws {
		for (typed, message) in [("bjr★", "a hotstring"), ("bonjuor ", "a correction"), ("ab .", "a sign after a space"), ("mot  ", "two spaces")] {
			let field = Field()
			let (model, counter) = try model(field)
			type(typed, model)
			check(field, counter, keys: typed.count, "\(message): \(field.before)")
			// Each number the widgets split is of the helper that wrote it, and nothing is lost between them.
			let day = today(counter)
			XCTAssertEqual(day.saved.reduce(0, +), day.produced - day.replaced, message)
			XCTAssertEqual(day.saved[Statistics.Helper.hotstring.rawValue] > 0, message == "a hotstring", message)
			XCTAssertEqual(day.saved[Statistics.Helper.completion.rawValue], 0, message)
		}
		let field = Field()
		let (model, counter) = try model(field)
		type("bonj", model)
		model.take(try XCTUnwrap(model.typist.tips().first { $0.kind == .word }))
		check(field, counter, keys: 4, "an offer: \(field.before)")
		XCTAssertGreaterThan(today(counter).produced, 4)
		XCTAssertEqual(today(counter).saved, [0, today(counter).produced - today(counter).replaced, 0])
	}

	func testADeadKeyWaitsForItsLetter() throws {
		let field = Field()
		let (model, counter) = try model(field) { $0.layout = "azerty" }
		model.typist.type(try XCTUnwrap(model.typist.layout.value("BracketLeft", [])))
		if model.typist.deadKey == nil { return XCTFail("no dead key: \(field.before)") }
		XCTAssertEqual(today(counter).keys, 0)
		model.typist.type("e")
		check(field, counter, keys: 1, field.before)
	}

	func testBackspaceIsAnErrorAndUndoIsNot() throws {
		let field = Field()
		let (model, counter) = try model(field)
		type("bjr★", model)
		model.typist.undo()
		XCTAssertEqual(today(counter).errors, 0)
		_ = model.press(Key(kind: .back), time: 0)
		_ = model.press(Key(kind: .word), time: 0)
		XCTAssertEqual(today(counter).errors, 2)
		XCTAssertEqual(today(counter).keys, 6)
	}

	/// A finger that stays on Backspace is one key, and what it takes with a slide comes back whole.
	func testASlideOnBackspaceIsOneKey() throws {
		let field = Field()
		let (model, counter) = try model(field)
		type("un mot", model)
		model.landOnBack()
		_ = model.press(Key(kind: .back), time: 0)
		model.eraseWords(2)
		model.endErasing()
		XCTAssertEqual(field.before, "")
		model.typist.undo()
		XCTAssertEqual(field.before, "un mot")
		XCTAssertEqual([today(counter).keys, today(counter).errors, today(counter).produced], [7, 1, 0])
	}

	/// Another number of helpers would give each its neighbor's keys.
	func testADayWithAnotherNumberOfHelpersIsRefused() {
		func day(_ saved: String) throws -> Statistics.Day {
			try JSONDecoder().decode(
				Statistics.Day.self, from: Data("{\"keys\":1,\"errors\":0,\"time\":1,\"produced\":0,\"replaced\":0\(saved)}".utf8))
		}
		XCTAssertEqual(try day("").saved, [0, 0, 0])
		XCTAssertEqual(try day(",\"saved\":[1,2,3]").saved, [1, 2, 3])
		XCTAssertThrowsError(try day(",\"saved\":[1,2]"))
	}

	/// What the user copied or saved is no typing.
	func testATextKeptIsNoTyping() throws {
		let field = Field()
		let (model, counter) = try model(field)
		type("adr", model)
		model.take(Tip(label: "Adresse", kind: .saved("1 rue des Lilas"), removed: "adr"))
		model.take(Tip(label: "copie", kind: .copied(" copie"), removed: ""))
		XCTAssertEqual(field.before, "1 rue des Lilas copie")
		XCTAssertEqual([today(counter).keys, today(counter).produced, today(counter).replaced], [3, 0, 0])
	}

	/// The letters that the big keys guess count for one key each, however much of the word they change.
	func testTheBigKeysCountToo() throws {
		let field = Field()
		let (model, counter) = try model(field) { $0.layout = "board-nine" }
		for letter in ["m", "o", "n"] {
			let key = try XCTUnwrap(model.board.keys.first { model.certain($0).contains { $0.lowercased() == letter } }, letter)
			model.press(key, .side(nil), time: clock.now)
		}
		XCTAssertEqual([field.before.count, today(counter).keys, today(counter).errors], [3, 3, 0])
		_ = model.press(Key(kind: .back), time: clock.now)
		XCTAssertEqual([field.before.count, today(counter).keys, today(counter).errors], [2, 4, 1])
	}

	// ======= What the widgets add =======

	func testEachHourHasItsNumbers() throws {
		let counter = try counter()
		counter.key()
		clock.now += 200
		counter.key(erases: true)
		clock.now += 3_600_000
		counter.key()
		counter.wrote(5, over: 1, by: .completion)
		let hours = try XCTUnwrap(counter.statistics.hours.values.first)
		XCTAssertEqual(counter.statistics.hours.count, 1)
		XCTAssertEqual(hours.keys.sorted().map { hours[$0]!.numbers }, [[2, 1, 200, 0, 0, 0, 0, 0], [1, 0, 0, 5, 1, 0, 4, 0]])
		XCTAssertEqual(hours.values.reduce(Statistics.Day(), +), today(counter))
	}

	func testTheHoursLastLessThanTheDays() throws {
		let counter = try counter()
		counter.key()
		clock.now += 86_400_000 * Double(try rules().widgets.hoursDays)
		counter.key()
		let saved = counter.saved()
		XCTAssertEqual([saved.days.count, saved.hours.count], [2, 1])
	}

	func testEachHelperHasWhatItSaved() throws {
		let counter = try counter()
		counter.wrote(12, over: 3, by: .hotstring)
		counter.wrote(4, over: 0, by: .completion)
		counter.wrote(2, over: 3, by: .correction)
		XCTAssertEqual(today(counter).saved, [9, 4, -1])
	}

	func testAFileOfAnEarlierVersionIsRead() throws {
		let old = Data(#"{"days":{"2026-12-29":{"keys":5,"errors":1,"time":900,"produced":3,"replaced":1}}}"#.utf8)
		let statistics = try JSONDecoder().decode(Statistics.self, from: old)
		XCTAssertEqual(statistics.days["2026-12-29"]?.numbers, [5, 1, 900, 3, 1, 0, 0, 0])
		XCTAssertEqual(statistics.hours, [:])
		let wrong = Data(#"{"days":{},"hours":{"2026-12-29":{"3":[1,2]}}}"#.utf8)
		XCTAssertThrowsError(try JSONDecoder().decode(Statistics.self, from: wrong))
	}

	func testTheKeysAreCountedForAWidgetAndNeverInAPassword() throws {
		let field = Field()
		let (model, counter) = try model(field)
		func press() {
			for key in [Key(kind: .character, code: "KeyA", text: nil, x: 0, y: 0, width: 1), Key(kind: .space)] {
				clock.now += 100
				_ = model.press(key, time: clock.now)
			}
		}
		press()
		XCTAssertNil(counter.tally)
		counter.tally = Tally([.keys, .languages], most: 100)
		press()
		XCTAssertEqual(counter.tally?.keys, [model.typist.layout.id: ["KeyA": 1, "Space": 1]])
		counter.listens = false
		press()
		XCTAssertEqual(counter.tally?.keys, [model.typist.layout.id: ["KeyA": 1, "Space": 1]])
	}

	// ======= The page =======

	func testOnAtFirstWithTheBarOff() throws {
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		XCTAssertTrue(settings.flag("stats"))
		XCTAssertFalse(settings.flag("statsBar"))
		settings["stats"] = .flag(false)
		XCTAssertFalse(settings.flag("stats"))
	}

	func testThePageSaysEachFigure() throws {
		var day = Statistics.Day()
		(day.keys, day.errors, day.time, day.produced, day.replaced) = (12_345, 617, 3_900_000, 700, 45)
		let lines = try rules().lines(day)
		XCTAssertEqual(lines.map(\.value.plain), ["40 mots par minute", "12 345", "617 (5 %)", "1 h 5 min"])
		XCTAssertTrue(lines.allSatisfy { !$0.name.isEmpty && !$0.how.isEmpty })
		XCTAssertEqual(try rules().lines(Statistics.Day()).map(\.value.plain), ["0 mots par minute", "0", "0 (0 %)", "0 min"])
	}

	func testTheFileKeepsNumbersAlone() throws {
		let field = Field()
		let (model, counter) = try model(field)
		type("secret", model)
		let json = String(decoding: try JSONEncoder().encode(counter.saved()), as: UTF8.self)
		XCTAssertFalse(json.contains("secret"))
		XCTAssertEqual(try JSONDecoder().decode(Statistics.self, from: Data(json.utf8)), counter.statistics)
	}
}

extension String {
	/// With ordinary spaces: the one between thousands differs with the version of the system.
	fileprivate var plain: String { map { $0.isWhitespace ? " " : String($0) }.joined() }
}
