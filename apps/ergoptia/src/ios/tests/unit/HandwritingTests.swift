// apps/ergoptia/src/ios/tests/unit/HandwritingTests.swift

import ErgoptiDictionary
import ErgoptiHandwriting
import XCTest

@testable import KeyboardCore

/// The writing area: the ink that both phones read alike (reading.cases.json, which HandwritingCasesTest.java replays too),
/// what the area keeps of the touches, and what the field gets.
final class HandwritingTests: XCTestCase {
	private struct Cases: Decodable {
		let least: Double
		let most: Int
		let elisions: [String]
		let words: [String: Int]
		let reading: [[String]]
		let gestures: [Order]

		struct Order: Decodable {
			let name, stroke, gesture: String
			let width, height: Double

			init(from decoder: any Decoder) throws {
				var all = try decoder.unkeyedContainer()
				name = try all.decode(String.self)
				stroke = try all.decode(String.self)
				width = try all.decode(Double.self)
				height = try all.decode(Double.self)
				gesture = try all.decode(String.self)
			}
		}
	}

	/// The words of the cases, each with its score, which a tree of the user's own words has not.
	private final class Words: Tree {
		private var kids = [0]
		private var letters: [UInt16] = [0]
		private var scores: [Int] = []
		private var bests: [Int]
		let heads: (any Tree)?

		init(_ words: [String: Int], after elisions: [String] = []) {
			let sorted = words.map { (Array($0.key.utf16), $0.value) }.sorted { $0.0.lexicographicallyPrecedes($1.0) }
			var nodes = [(sorted[...], 0)]
			kids = []
			var node = 0
			while node < nodes.count {
				var (left, depth) = nodes[node]
				kids.append(nodes.count)
				let ends = left.first?.0.count == depth
				scores.append(ends ? left.removeFirst().1 : 0)
				while let first = left.first {
					let same = left.prefix { $0.0[depth] == first.0[depth] }
					letters.append(first.0[depth])
					nodes.append((same, depth + 1))
					left = left.dropFirst(same.count)
				}
				node += 1
			}
			kids.append(nodes.count)
			bests = scores
			for node in bests.indices.reversed() { for kid in kids[node]..<kids[node + 1] { bests[node] = max(bests[node], bests[kid]) } }
			let promise = bests[0]
			heads = elisions.isEmpty ? nil : Words(Dictionary(uniqueKeysWithValues: elisions.map { ($0 + "’", promise) }))
		}

		func children(_ node: Int) -> Int { kids[node] }
		func letter(_ node: Int) -> UInt16 { letters[node] }
		func score(_ node: Int) -> Int { scores[node] }
		func best(_ node: Int) -> Int { bests[node] }
	}

	private static let cases = Result { try JSONDecoder().decode(Cases.self, from: Fixtures.inkCases()) }
	private static let model = Result { try Data(contentsOf: Fixtures.resources.appendingPathComponent("handwriting.bin")) }

	private func stroke(_ points: String, isPen: Bool = true) -> Ink.Stroke {
		let all = points.split(separator: " ").map { point in
			let at = point.split(separator: ",").compactMap { Float($0) }
			return Ink.Point(x: at[0], y: at[1])
		}
		var stroke = Ink.Stroke(pen: isPen, first: all[0])
		for point in all.dropFirst() { stroke.add(point) }
		return stroke
	}

	private func ink(_ strokes: String) -> Ink { Ink(strokes: strokes.split(separator: ";").map { stroke(String($0)) }) }

	/// A recorded ink, as large as on a phone, where a small letter is far higher than a dot.
	private func recorded(_ name: String) throws -> Ink {
		let one = try XCTUnwrap(HandwritingTests.cases.get().reading.first { $0[0] == name }, name)
		return Ink(strokes: ink(one[1]).strokes.map { stroke in
			let points = stroke.points.map { Ink.Point(x: $0.x * 40, y: $0.y * 40) }
			var large = Ink.Stroke(pen: true, first: points[0])
			for point in points.dropFirst() { large.add(point) }
			return large
		})
	}

	/// The answers of the cases, without what each costs, and these costs.
	private func answer(_ text: String) -> (said: String, costs: [Double]) {
		if text.isEmpty { return ("", []) }
		let words = text.components(separatedBy: " / ").map { $0.components(separatedBy: " | ") }
		var costs: [Double] = []
		let said = words.map { readings in
			readings.map { reading in
				let parts = reading.split(separator: " ")
				costs.append(Double(parts.last!)!)
				return parts.dropLast().joined(separator: " ")
			}.joined(separator: " | ")
		}.joined(separator: " / ")
		return (said, costs)
	}

	func testEachInkIsItsWords() throws {
		let cases = try HandwritingTests.cases.get()
		let reader = try Reader(model: [UInt8](HandwritingTests.model.get()))
		let tree = Words(cases.words, after: cases.elisions)
		XCTAssertGreaterThan(cases.reading.count, 20)
		for one in cases.reading {
			let words = reader.read(ink(one[1]), least: cases.least, most: cases.most, in: [tree])
			let said = words.map { ($0.apart ? "␣" : "") + $0.readings.map(\.text).joined(separator: " | ") }.joined(separator: " / ")
			let expected = answer(one[2])
			XCTAssertEqual(said, expected.said, one[0])
			let costs = words.flatMap { $0.readings.map { Double($0.cost) } }
			for (cost, wanted) in zip(costs, expected.costs) { XCTAssertEqual(cost, wanted, accuracy: 0.05, one[0]) }
		}
	}

	func testEachOrderIsItsOwn() throws {
		for one in try HandwritingTests.cases.get().gestures {
			XCTAssertEqual(InkGesture(stroke(one.stroke), width: one.width, height: one.height).rawValue, one.gesture, one.name)
		}
	}

	/// A word that two languages have is one reading, and no more readings are given than asked.
	func testAWordOfTwoLanguagesIsReadOnce() throws {
		let cases = try HandwritingTests.cases.get()
		let reader = try Reader(model: [UInt8](HandwritingTests.model.get()))
		let tree = Words(cases.words, after: cases.elisions)
		let words = reader.read(try recorded("déjà"), least: 6, most: 1, in: [tree, tree])
		XCTAssertEqual(words.map { $0.readings.map(\.text) }, [["déjà"]])
		XCTAssertTrue(reader.read(Ink(), least: 6, most: 1, in: [tree]).isEmpty)
	}

	/// Another format, other frames, or a length that is not its own.
	func testAnotherFileIsRefused() throws {
		let model = try HandwritingTests.model.get()
		var (format, frames) = (model, model)
		format[0] += 1
		frames[4] += 1
		for wrong in [format, frames, Data(), model.dropLast(), model + [0]] { XCTAssertThrowsError(try InkReader(Data(wrong))) }
	}

	// ======= The area =======

	private func point(_ x: Float, _ y: Float) -> Ink.Point { Ink.Point(x: x, y: y) }

	/// Writes a stroke on a sheet of 300 by 150 points.
	@discardableResult
	private func write(_ points: [(Float, Float)], isPen: Bool = true, on sheet: inout InkSheet) -> InkGesture {
		_ = sheet.begin(isPen: isPen, point(points[0].0, points[0].1))
		for (x, y) in points.dropFirst() { sheet.go(point(x, y)) }
		return sheet.end(width: 300, height: 150)
	}

	private static let letter: [(Float, Float)] = [(100, 50), (95, 60), (100, 72), (108, 60)]

	func testTheSheetKeepsWhatIsWritten() {
		var sheet = InkSheet()
		XCTAssertFalse(sheet.isWet)
		XCTAssertEqual(write(Self.letter, on: &sheet), .none)
		sheet.go(point(1, 1))
		XCTAssertEqual(sheet.end(width: 300, height: 150), .none, "no stroke goes on")
		sheet.lose()
		XCTAssertEqual(sheet.strokes.map(\.points.count), [4])
		XCTAssertEqual(sheet.take().strokes.count, 1)
		XCTAssertFalse(sheet.isWet)
	}

	func testPointsAtOnePlaceAreOne() {
		var sheet = InkSheet()
		write([(10, 10), (10.2, 10.1), (10.4, 10)], on: &sheet)
		XCTAssertEqual(sheet.strokes[0].points.count, 1)
	}

	func testThePenTakesThePlaceOfTheHand() {
		var sheet = InkSheet()
		XCTAssertTrue(sheet.begin(isPen: false, point(200, 140)))
		XCTAssertTrue(sheet.begin(isPen: true, point(20, 40)))
		XCTAssertFalse(sheet.begin(isPen: false, point(220, 140)), "a stroke goes on")
		XCTAssertEqual(sheet.end(width: 300, height: 150), .none)
		XCTAssertEqual(sheet.strokes.map(\.pen), [true])
		XCTAssertFalse(sheet.begin(isPen: false, point(220, 140)), "once a pen wrote, no finger does")
	}

	func testAPalmLeavesNothing() {
		var sheet = InkSheet()
		XCTAssertTrue(sheet.begin(isPen: false, point(200, 140)))
		sheet.lose()
		XCTAssertFalse(sheet.isWet)
	}

	func testAZigzagStrikesOutWhatItCovers() {
		var sheet = InkSheet()
		let zigzag: [(Float, Float)] = (0..<7).map { ($0 % 2 == 0 ? 80 : 130, 60 + Float($0)) }
		write(Self.letter, on: &sheet)
		write([(100, 30), (104, 26)], on: &sheet)
		write(Self.letter.map { ($0.0 + 100, $0.1) }, on: &sheet)
		XCTAssertEqual(write(zigzag, on: &sheet), .none)
		XCTAssertEqual(sheet.strokes.map(\.points[0].x), [200], "the other letter stays, the accent goes")
		// It covers nothing: it is writing.
		write(zigzag, on: &sheet)
		XCTAssertEqual(sheet.strokes.count, 2)
		sheet.dry()
		XCTAssertEqual(write(zigzag, on: &sheet), .erase)
		XCTAssertFalse(sheet.isWet)
	}

	// ======= What comes when =======

	func testWhatIsAskedComesAfterTheInk() {
		let turns = InkTurns()
		var done = ""
		turns.after { done += "a" }
		turns.send()
		turns.after { done += "c" }
		turns.send()
		turns.after { done += "e" }
		turns.come { done += "b" }
		XCTAssertEqual(done, "abc", "what was asked between two inks does not wait for the second")
		turns.come { done += "d" }
		XCTAssertEqual(done, "abcde")
	}

	func testInkOfAnotherFieldGoesNowhere() {
		let turns = InkTurns()
		turns.send()
		turns.after { XCTFail("the field is gone") }
		turns.leave()
		turns.come { XCTFail("the field is gone") }
		var isDone = false
		turns.after { isDone = true }
		XCTAssertTrue(isDone)
	}

	// ======= What the field gets =======

	private func word(_ readings: (String, Float)...) -> InkWord {
		InkWord(readings: readings.map { Reader.Reading(text: $0.0, cost: $0.1) }, apart: false, left: 0, right: 1)
	}

	private func model(_ field: Field, words: WordService? = nil, _ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let model = try Fixtures.model(field, words, change)
		model.start(.text)
		return model
	}

	func testRecordedInkBecomesText() throws {
		let field = Field()
		let model = try model(field, words: try Fixtures.words())
		let reader = try InkReader(HandwritingTests.model.get())
		for name in ["êtes", "déjà"] { model.write(ink: reader.read(try recorded(name), try model.typist.ink())) }
		XCTAssertEqual(field.before, "Êtes déjà")
		_ = model.press(Key(kind: .back), time: 0)
		XCTAssertEqual(field.before, "Êtes", "a word written by hand is taken back whole")
	}

	func testTheTextBeforeChooses() throws {
		let field = Field()
		field.before = "il y "
		let model = try model(field, words: try Fixtures.words())
		model.write(ink: [word(("z", 1), ("a", 1.1), ("Z", 2))])
		XCTAssertEqual(field.before, "il y a")
		XCTAssertTrue(model.tips().contains { $0.kind == .drawn && $0.label == "z" }, "the other readings are offered")
	}

	func testWhatIsElidedIsExpectedToo() throws {
		let words = try Fixtures.words()
		var arbre = InkReading(word: "l’arbre", text: "l’arbre", cost: 1, elided: 2)
		XCTAssertEqual(words.inked([arbre], after: "sous "), ["l’arbre"])
		arbre = InkReading(word: "l’zzz", text: "l’zzz", cost: 0.9, elided: 2)
		let first = InkReading(word: "l’eau", text: "l’eau", cost: 1, elided: 2)
		XCTAssertEqual(words.inked([arbre, first], after: "dans ").first, "l’eau")
		let unknown = InkReading(word: "zz’eau", text: "zz’eau", cost: 0.5, elided: 3)
		XCTAssertEqual(words.inked([unknown, first], after: "").count, 2)
	}

	/// Without a language to expect words, the readings stay as the ink gives them, the first of two equals first.
	func testNothingIsExpectedWithoutALanguage() throws {
		let words = try Fixtures.words(offered: [])
		let readings = [("Eau", 1), ("eux", 1), ("eut", 0.5)].map { InkReading(word: $0.0.lowercased(), text: $0.0, cost: $0.1, elided: 0) }
		XCTAssertEqual(words.inked(readings, after: ""), ["eut", "Eau", "eux"])
	}

	func testANameTakesItsCapital() throws {
		let words = try Fixtures.words()
		_ = try words.ink(names: ["Yannick"])
		XCTAssertEqual(words.inked(InkReading.all([.init(text: "yannick", cost: 1), .init(text: "Yannick", cost: 2)]), after: "avec "), ["Yannick"])
	}

	func testSignsAndJoinedWords() throws {
		let field = Field()
		let model = try model(field)
		XCTAssertEqual(try model.typist.ink().trees.count, 0)
		model.write(ink: [word(("bon", 1)), word((",", 1))])
		model.joinInk()
		model.write(ink: [word(("jour", 1))])
		XCTAssertEqual(field.before, "Bon,jour")
		model.write(ink: [word(("ami", 1), ("AMI", 2))])
		XCTAssertEqual(field.before, "Bon,jour ami")
	}

	func testShiftKeepsItsCapitals() throws {
		let field = Field()
		let model = try model(field)
		_ = model.press(Key(kind: .caps), time: 0)
		model.write(ink: [word(("ici", 1), ("Ici", 2))])
		XCTAssertEqual(field.before, "ICI")
	}

	func testTheButtonOpensAndClosesTheArea() throws {
		let model = try model(Field())
		_ = model.press(Key(kind: .ink), time: 0)
		XCTAssertEqual(model.page, .ink)
		XCTAssertTrue(model.page.isList)
		XCTAssertFalse(model.board.keys.isEmpty)
		_ = model.press(Key(kind: .ink), time: 0)
		XCTAssertEqual(model.page, .letters)
	}

	/// What the area costs on opening and for a word: the figures go in the log of the tests.
	func testAWordIsReadWhileTheHandGoesOn() throws {
		let start = Date()
		let reader = try Carried(folder: Fixtures.resources).ink()
		let words = try Fixtures.words().ink(names: [])
		let opened = Date()
		let ink = try recorded("déjà")
		XCTAssertFalse(reader.read(ink, words).isEmpty)
		print("ink: open \(opened.timeIntervalSince(start)) s, a word \(Date().timeIntervalSince(opened)) s, not optimized")
	}
}
