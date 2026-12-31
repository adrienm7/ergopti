// apps/ergoptia/src/ios/tests/unit/BrailleTests.swift

import ErgoptiDictionary
import Foundation
import XCTest

@testable import KeyboardCore

/// Braille of six dots: the readings both phones share, then the words of contracted braille in the text (BrailleTest.java).
final class BrailleTests: XCTestCase {
	private static let ids = ["fr", "fr_contracted", "en", "en_contracted"]
	/// The time a code may take to be read, far above the few milliseconds it takes: a keyboard opens in much less.
	private static let mostReading = 0.1

	private var words: WordService!
	private let field = Field()
	private var model: KeyboardModel!
	private var time = 0.0

	override func setUpWithError() throws {
		words = try Fixtures.words(offered: ["fr", "en"])
	}

	/// Opens the board in a code, on an empty field.
	private func open(_ code: String, _ kind: FieldKind = .text) throws {
		field.before = ""
		model = try Fixtures.model(field, words) {
			$0.layout = "board-braille"
			$0["caps"] = .flag(false)
			$0["brailleCode"] = .text(code)
		}
		model.start(kind)
	}

	/// Presses the dots of each cell together.
	private func cells(_ all: String...) throws {
		for dots in all {
			model.press(
				together: try dots.map { dot in
					try XCTUnwrap(model.board.keys.first { model.value($0) == Signal.value(String(dot)) }, "\(dot)")
				})
		}
	}

	private func press(_ kind: KeyKind) throws {
		time += 1
		_ = model.press(try XCTUnwrap(model.board.keys.first { $0.kind == kind }), time: time)
	}

	/// The lines of a file of the build, field by field.
	private func lines(_ name: String) throws -> [[String]] {
		try String(contentsOf: Fixtures.out.appendingPathComponent(name), encoding: .utf8).split(separator: "\n")
			.map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
	}

	private final class Known: KnownWords {
		let isReady: Bool
		private let scores: [String: Int]

		init(_ scores: [String: Int], isReady: Bool) { (self.scores, self.isReady) = (scores, isReady) }

		func likely(_ word: String) -> Int { scores[word] ?? 0 }
	}

	/// Words by chance, the same for each reader: every doubt of a cell is met with and without a known word.
	private final class Weighed: KnownWords {
		let isReady: Bool

		init(isReady: Bool) { self.isReady = isReady }

		func likely(_ word: String) -> Int { word.utf16.reduce(0) { $0 + Int($1) } % 4 }
	}

	// ======= The codes =======

	func testEveryReadingIsTheSharedOne() throws {
		let likely = Dictionary(grouping: try lines("braille-likely.tsv"), by: { $0[0] }).mapValues { rows in
			Dictionary(uniqueKeysWithValues: rows.map { ($0[1], Int($0[2])!) })
		}
		let cases = try lines("braille.tsv")
		XCTAssertGreaterThanOrEqual(cases.count, 100)
		for (id, rows) in Dictionary(grouping: cases, by: { $0[0] }) {
			let code = try Fixtures.braille(id)
			for (isReady, column) in [(true, 2), (false, 3)] {
				let known = Known(likely[id] ?? [:], isReady: isReady)
				let words = try XCTUnwrap(BrailleWords(code, known: known), id)
				for row in rows {
					let cells = row[1].split(separator: " ").map { BrailleCode.cell(of: String($0))! }
					XCTAssertEqual(words.read(cells) ?? "", row[column], "\(id) \(row[1]), words: \(isReady)")
				}
			}
		}
	}

	/// Cells no hand would write: thousands of mixed ones, read as braille-words.cjs does.
	func testMixedCellsAreReadAlike() throws {
		let cases = try lines("braille-mixed.tsv")
		XCTAssertGreaterThan(cases.count, 5000)
		var wrong: [String] = []
		for (id, rows) in Dictionary(grouping: cases, by: { $0[0] }) {
			for (known, column) in [(Weighed(isReady: true), 2), (Weighed(isReady: false), 3)] {
				let words = try XCTUnwrap(BrailleWords(Fixtures.braille(id), known: known), id)
				for row in rows {
					let read = words.read(row[1].split(separator: " ").map { BrailleCode.cell(of: String($0))! }) ?? ""
					if read != row[column] { wrong.append("\(id) \(row[1]), words: \(known.isReady): \(row[column]) / \(read)") }
				}
			}
		}
		XCTAssertEqual(wrong.count, 0, wrong.prefix(20).joined(separator: "\n"))
	}

	func testEveryCellOfTheCodesIsWritten() throws {
		for id in ["fr", "en"] {
			let code = try Fixtures.braille(id)
			XCTAssertGreaterThanOrEqual(code.letters.count, 30)
			for (cell, text) in code.letters {
				try open(id, .address)
				try cells("1", BrailleCode.points(cell).filter { $0 != " " })
				XCTAssertEqual(field.before, "a" + text, "\(id) \(BrailleCode.points(cell))")
			}
			for (sign, text) in code.pairs {
				try open(id, .address)
				for cell in sign { try cells(BrailleCode.points(cell).filter { $0 != " " }) }
				XCTAssertEqual(field.before, text, "\(id) \(sign.map(BrailleCode.points))")
			}
		}
	}

	func testACodeIsReadFast() throws {
		for id in BrailleTests.ids {
			let started = ProcessInfo.processInfo.systemUptime
			_ = try Fixtures.braille(id)
			XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, BrailleTests.mostReading, id)
		}
	}

	/// The words of the phone may go before the board does.
	func testWordsThatWentAwayTellNothing() throws {
		let code = try Fixtures.braille("fr_contracted")
		var known: Known? = Known([:], isReady: true)
		let words = try XCTUnwrap(BrailleWords(code, known: XCTUnwrap(known)))
		known = nil
		XCTAssertEqual(words.read([0b11]), "bien")
	}

	func testAWrongCodeIsRefused() throws {
		let plain = try Fixtures.layout("board-braille")
		XCTAssertThrowsError(try plain.braille("fr") { _ in throw KeyboardDataError("no file") })
		XCTAssertNoThrow(try Fixtures.layout("board-morse-two").braille("fr") { _ in throw KeyboardDataError("never asked") })
	}

	/// A code whose cells are no dots, or whose words stand nowhere, is a fault of the build: it is refused whole, and named.
	func testACodeAtFaultIsRefused() throws {
		func code(_ id: String, _ change: (inout [String: Any]) -> Void) throws -> String {
			do {
				_ = try BrailleCode(id) { name in
					let file = Fixtures.resources.appendingPathComponent("braille/\(name).json")
					guard name == id, var json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
					else { return try Data(contentsOf: file) }
					change(&json)
					return try JSONSerialization.data(withJSONObject: json)
				}
				return "read"
			} catch let error as KeyboardDataError { return "\(error)" }
		}
		XCTAssertEqual(try code("fr") { _ in }, "read")
		for dots in ["7", "1a", ""] {
			XCTAssertTrue(try code("fr") { $0["capital"] = dots }.contains("« \(dots) » is no cell"), dots)
		}
		XCTAssertTrue(
			try code("en_contracted") { $0["apostrophe"] = ["elided": false, "after": ["s"], "short": [Any]()] as [String: Any] }
				.contains("« s » has no apostrophe"))
		XCTAssertTrue(
			try code("fr_contracted") { $0["groups"] = [["text": "ch", "dots": "1", "left": "under", "right": "any"]] }.contains("« under »"))
	}

	/// The application shows how each text is written, in the code of the settings.
	func testTheGuideFollowsTheCode() throws {
		func guide(_ id: String) throws -> [String: String] {
			let board = try XCTUnwrap(Fixtures.layout("board-braille", braille: id).big)
			return Dictionary(board.guide.map { ($0.text, $0.how) }, uniquingKeysWith: { first, _ in first })
		}
		XCTAssertEqual(try guide("fr")["b"], "points 1 2")
		XCTAssertEqual(try guide("fr")["1"], "point 6, puis points 1 6")
		XCTAssertNil(try guide("fr")["bien"])
		XCTAssertEqual(try guide("fr_contracted")["bien"], "points 1 2")
		XCTAssertEqual(try guide("en_contracted")["the"], "points 2 3 4 6")
	}

	// ======= In the text =======

	/// The word is in the text from its first cell, so a message sent without a space loses nothing.
	func testAContractedWordIsReadAsItComes() throws {
		try open("fr_contracted")
		try cells("12")
		XCTAssertEqual(field.before, "bien")
		try cells("256")
		XCTAssertEqual(field.before, "bien.")
		try press(.back)
		XCTAssertEqual(field.before, "bien", "Backspace took the last cell back")
		try press(.back)
		XCTAssertEqual(field.before, "")
		try cells("36", "235", "26", "1456", "15")
		XCTAssertEqual(field.before, "comprendre")
		try press(.space)
		try cells("24")
		try press(.space)
		XCTAssertEqual(field.before, "comprendre il ")
		try press(.back)
		try press(.back)
		XCTAssertEqual(field.before, "comprendre i", "a word that ended is erased letter by letter")
	}

	func testEnglishIsContractedToo() throws {
		try open("en_contracted")
		try cells("6", "2346")
		try press(.space)
		try cells("5", "1345")
		XCTAssertEqual(field.before, "The name")
		try press(.space)
		try cells("1346", "3", "234", "256")
		XCTAssertEqual(field.before, "The name it's.")
	}

	/// The English sign that opens a quotation asks a question after a word.
	func testTheSamePointsOpenAndAsk() throws {
		try open("en")
		try cells("236", "6", "1", "236")
		XCTAssertEqual(field.before, "\"A?")
	}

	/// Cells without a meaning yet leave the text alone, and the bar shows them.
	func testTheBarShowsTheCellsThatMeanNothing() throws {
		try open("fr_contracted")
		try cells("45")
		XCTAssertEqual(field.before, "")
		XCTAssertEqual(model.tips().map(\.label), ["4 5"])
		try cells("15")
		XCTAssertEqual(field.before, "€")
		field.before = ""
		try cells("45")
		try press(.space)
		XCTAssertEqual(field.before, " ", "cells without a meaning are let go")
		// The word that stands in the text needs no other place, and stays while the next cell means nothing.
		try open("fr_contracted")
		try cells("1", "3")
		XCTAssertEqual(field.before, "a'")
		XCTAssertFalse(model.tips().contains { $0.kind == .signals })
		try cells("45")
		XCTAssertEqual(field.before, "a'")
		XCTAssertEqual(model.tips().map(\.label), ["1", "3", "4 5"])
		try press(.back)
		XCTAssertEqual(field.before, "a'")
		XCTAssertFalse(model.tips().contains { $0.kind == .signals })
	}

	/// A cell that makes nothing of a word leaves it as it was; taken back, the word is still there.
	func testACellTakenBackLeavesTheWord() throws {
		try open("fr_contracted")
		try cells("236")
		let word = field.before
		XCTAssertFalse(word.isEmpty)
		XCTAssertFalse(model.tips().contains { $0.kind == .signals }, "it is in the text: the bar shows no cell")
		try cells("56")
		XCTAssertEqual(field.before, word)
		XCTAssertEqual(model.tips().map(\.label), ["2 3 6", "5 6"])
		try press(.back)
		XCTAssertEqual(field.before, word)
		XCTAssertFalse(model.tips().contains { $0.kind == .signals })
	}

	/// Shift stands for the sign of the capital: once for the first letter, twice for them all.
	func testShiftHoldsForTheWord() throws {
		try open("fr_contracted")
		try press(.shift)
		XCTAssertEqual(model.shift, .once)
		try cells("235", "26", "1456", "15")
		XCTAssertEqual(field.before, "Prendre")
		XCTAssertEqual(model.shift, .off, "a Shift pressed once is for one word")
		try open("fr_contracted")
		try press(.shift)
		_ = model.press(try XCTUnwrap(model.board.keys.first { $0.kind == .shift }), time: time)
		XCTAssertEqual(model.shift, .locked)
		try cells("235", "26", "1456", "15")
		XCTAssertEqual(field.before, "PRENDRE")
	}

	/// Another text before the cursor than the one of the cells: they were those of another word.
	func testATextThatChangedBeginsAnotherWord() throws {
		try open("fr_contracted")
		try cells("12")
		field.before = "oui "
		try cells("24")
		XCTAssertEqual(field.before, "oui il")
		field.before = "non"
		try press(.back)
		XCTAssertEqual(field.before, "no")
	}

	/// An address is written letter by letter: no word is looked for there.
	func testAnAddressHasNoContraction() throws {
		try open("fr_contracted", .address)
		try cells("12", "24")
		XCTAssertEqual(field.before, "bi")
	}

	private struct Followed: Decodable {
		struct Case: Decodable {
			let code, cells: String
			let fields: [[String]]
		}

		let cases: [Case]
	}

	/// One keyboard goes from field to field: what the one before took changes nothing in the next (braille_fields_vectors.json).
	func testEachFieldTakesWhatItAsksFor() throws {
		let all = try JSONDecoder().decode(Followed.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/braille_fields_vectors.json")))
		XCTAssertGreaterThan(all.cases.count, 3)
		for item in all.cases {
			try open(item.code)
			for (place, pair) in item.fields.enumerated() {
				var manners = FieldManners()
				manners.isCode = ["plain", "password"].contains(pair[0])
				field.before = ""
				model.start(pair[0] == "address" ? .address : .text, manners)
				try cells(item.cells)
				XCTAssertEqual(field.before, pair[1], "\(item.code), \(pair[0]) at \(place)")
			}
		}
	}

	/// Keys kept by a screen after their keyboard is gone hold no Shift.
	func testTheKeysOutliveTheirKeyboard() throws {
		try open("fr_contracted")
		try press(.shift)
		let keys = try XCTUnwrap(model.big)
		XCTAssertEqual(keys.shift, .once)
		model = nil
		XCTAssertEqual(keys.shift, .off)
	}

	/// A cell is one key; the letters it wrote besides are the work of the keyboard.
	func testACellCountsForOneKey() throws {
		try open("fr_contracted")
		let counter = TypingCounter(Statistics(), rules: try StatisticsRules(json: Data(Fixtures.text("statistics.json").utf8)))
		counter.listens = true
		model.typist.counter = counter
		try cells("12")
		var day = counter.statistics.sum(days: 1, until: Date())
		XCTAssertEqual([day.keys, day.errors, day.produced], [1, 0, 4])
		try press(.back)
		day = counter.statistics.sum(days: 1, until: Date())
		XCTAssertEqual([day.keys, day.errors, day.produced], [2, 1, 4])
	}

	func testTheWordsSayWhichIsLikelier() {
		XCTAssertGreaterThan(words.likely("bonjour"), words.likely("anticonstitutionnellement"))
		XCTAssertGreaterThan(words.likely("anticonstitutionnellement"), 0)
		XCTAssertEqual(words.likely("Bonjour"), words.likely("bonjour"))
		XCTAssertGreaterThan(words.likely("cœur"), 0)
		XCTAssertEqual(words.likely("coeur"), 0, "the dictionaries write it with its joined letters")
		XCTAssertEqual(words.likely("bonjxur"), 0)
	}

	/// The words of a language that is not installed: every cell is read without them.
	func testNoWordIsKnownWithoutADictionary() throws {
		let model = try Fixtures.model(field, nil) {
			$0.layout = "board-braille"
			$0["brailleCode"] = .text("fr_contracted")
		}
		let keys = try XCTUnwrap(model.bigKeys)
		XCTAssertFalse(keys.isReady)
		XCTAssertEqual(keys.likely("bonjour"), 0)
	}
}
