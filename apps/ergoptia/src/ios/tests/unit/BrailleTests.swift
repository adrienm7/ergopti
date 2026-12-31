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
		private let score: (String) -> Int

		init(isReady: Bool, _ score: @escaping (String) -> Int) { (self.isReady, self.score) = (isReady, score) }

		func likely(_ word: String) -> Int { score(word) }
	}

	/// The cells of a line of these files.
	private func read(_ dots: String) -> [BrailleCode.Cell] { dots.split(separator: " ").map { BrailleCode.cell(of: String($0))! } }

	/// A code whose file was changed.
	private func code(_ id: String, _ changed: String, _ change: (inout [String: Any]) -> Void) throws -> BrailleCode {
		try BrailleCode(id) { name in
			let data = Data(try Fixtures.text("braille/\(name).json").utf8)
			guard name == changed, var file = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
			change(&file)
			return try JSONSerialization.data(withJSONObject: file)
		}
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
				let known = Known(isReady: isReady) { likely[id]?[$0] ?? 0 }
				let words = try XCTUnwrap(BrailleWords(code, known: known), id)
				for row in rows {
					XCTAssertEqual(words.read(read(row[1])) ?? "", row[column], "\(id) \(row[1]), words: \(isReady)")
				}
			}
		}
	}

	/// Thousands of mixed cells no hand would write, which the build of Android reads with braille-words.cjs.
	func testEveryMixedReadingIsTheSharedOne() throws {
		let file = Fixtures.prepared.appendingPathComponent("braille-mixed.tsv")
		let cases = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
			.map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
		var count = 0
		for (id, rows) in Dictionary(grouping: cases, by: { $0[0] }) {
			let code = try Fixtures.braille(id)
			for (isReady, column) in [(true, 2), (false, 3)] {
				// Words by chance, the same for both readers: each doubt of a cell is met with and without a known word.
				let known = Known(isReady: isReady) { $0.utf16.reduce(0) { $0 + Int($1) } % 4 }
				let words = try XCTUnwrap(BrailleWords(code, known: known), id)
				for row in rows {
					let text = words.read(read(row[1]))
					XCTAssertEqual(text ?? "", row[column], "\(id) \(row[1]), words: \(isReady)")
					if text != nil { count += 1 }
				}
			}
		}
		XCTAssertGreaterThan(count, 5000)
	}

	/// The words may leave before the keys do: what is read then is what is read without them.
	func testTheReadingGoesOnWithoutItsWords() throws {
		var known: Known? = Known(isReady: true) { $0 == "musicien" ? 1 : 0 }
		let words = try XCTUnwrap(BrailleWords(Fixtures.braille("fr_contracted"), known: known!))
		let cells = read("134 136 234 24 14 256")
		XCTAssertEqual(words.read(cells), "musicien")
		known = nil
		XCTAssertEqual(words.read(cells), "music.")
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

	/// What a code says when its language has none of it, and what stops the build when a file is wrong.
	func testACodeSaysWhatItHas() throws {
		let letters = #"{"letters":[{"text":"a","dots":"1"}],"digits":[],"pairs":[],"opens":[],"capital":"6","number":"3456","letter":"56"}"#
		func code(words: String = "[]", groups: String = "[]", after: String = "") throws -> BrailleCode {
			let more = #"{"opens":[],"words":\#(words),"closes":[],"groups":\#(groups),"endings":[],"prefixes":[],"#
				+ #""plural":"","emphasis":"","spelledNames":false,"apostrophe":{"elided":false,"after":[\#(after)],"short":[]}}"#
			return try BrailleCode("xx_contracted") { Data(($0 == "xx" ? letters : more).utf8) }
		}
		XCTAssertEqual(try BrailleCode("xx") { _ in Data(letters.utf8) }.opens, [:])
		let bare = try XCTUnwrap(code(words: #"[{"text":"and","dots":"1 2"}]"#).contractions)
		XCTAssertEqual(bare.words, [[1, 2]: "and"])
		XCTAssertEqual(bare.plural, "")
		XCTAssertNil(bare.emphasis)
		XCTAssertFalse(bare.spelledNames || bare.isElided)
		XCTAssertTrue(bare.shorts.isEmpty && bare.owns.isEmpty)
		XCTAssertThrowsError(try code(words: #"[{"text":"and","dots":"1 7"}]"#), "a cell has six dots")
		XCTAssertThrowsError(try code(after: #""s""#), "nothing says where the apostrophe is")
		XCTAssertThrowsError(try code(groups: #"[{"text":"an","dots":"1","left":"middle","right":"any"}]"#))
		XCTAssertNil(BrailleCode.cell(of: ""), "no dot is no cell")
	}

	/// The words of the phone may go before the board does.
	func testWordsThatWentAwayTellNothing() throws {
		let code = try Fixtures.braille("fr_contracted")
		var known: Known? = Known(isReady: true) { _ in 0 }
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

	/// A file with a mistake is refused, and the error names it.
	func testAMistakeInACodeIsNamed() throws {
		func refusal(_ changed: String, _ change: (inout [String: Any]) -> Void) -> String? {
			var said: String?
			XCTAssertThrowsError(try code("en_contracted", changed, change)) { said = ($0 as? KeyboardDataError)?.description }
			return said
		}
		for dots in ["7", "", "1a"] { XCTAssertEqual(refusal("en") { $0["capital"] = dots }, "braille: « \(dots) » is no cell") }
		XCTAssertEqual(
			refusal("en_contracted") { $0["apostrophe"] = ["elided": false, "after": ["'s", "nt"], "short": []] as [String: Any] },
			"braille: « nt » has no apostrophe")
		XCTAssertEqual(
			refusal("en_contracted") { $0["groups"] = [["text": "and", "dots": "12346", "left": "before", "right": "any"]] },
			"braille: nothing is at the left « before »")
	}

	/// The last of two signs written with the same cells is meant, as on Android.
	func testTheLastOfTwoSignsWithTheSameCellsIsMeant() throws {
		let code = try code("en", "en") {
			$0["letters"] = [["text": "a", "dots": "1"], ["text": "z", "dots": "1"]]
			$0["pairs"] = [["text": "(", "dots": "5 126"], ["text": "[", "dots": "5 126"]]
		}
		XCTAssertEqual(code.letters, [1: "z"])
		XCTAssertEqual(code.pairs, [read("5 126"): "["])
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

	/// Taken back, such a cell leaves nothing: neither in the text nor in the bar.
	func testACellThatMeansNothingIsTakenBackAlone() throws {
		try open("fr_contracted")
		field.before = "oui "
		try cells("45")
		XCTAssertEqual(model.tips().map(\.label), ["4 5"])
		try press(.back)
		XCTAssertEqual(field.before, "oui ")
		XCTAssertFalse(model.tips().contains { $0.kind == .signals })
		try cells("12")
		XCTAssertEqual(field.before, "oui bien")
		XCTAssertFalse(model.tips().contains { $0.kind == .signals }, "a word that stands in the text needs no other place")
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
		XCTAssertGreaterThan(words.likely("cœur"), words.likely("bonjxur"), "the dictionaries have it with its joined letter")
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
