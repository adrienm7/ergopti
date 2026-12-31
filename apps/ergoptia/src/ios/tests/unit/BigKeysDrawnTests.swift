// apps/ergoptia/src/ios/tests/unit/BigKeysDrawnTests.swift

import Foundation
import XCTest

@testable import ErgoptiDictionary
@testable import KeyboardCore

/// How the big keys look and what a screen reader says of them, which touch each one takes, and what the screen is told.
final class BigKeysDrawnTests: XCTestCase {
	/// The size of a column and of a row, in points.
	private static let unit = SIMD2<Float>(60, 50)
	private static let slack: Float = 0.5

	private var clock = HandClock()

	private func model(_ id: String, _ field: Field = Field(), _ words: WordService? = nil, _ change: (inout Settings) -> Void = { _ in }) throws
		-> KeyboardModel
	{
		clock = HandClock()
		let model = try Fixtures.model(field, words, pause: clock) {
			$0.layout = id
			$0["caps"] = .flag(false)
			change(&$0)
		}
		model.setWidth(390, centerMargin: 0)
		model.start(.text)
		return model
	}

	private func area(_ key: Key) -> Area {
		let unit = BigKeysDrawnTests.unit
		return Area(left: key.x * unit.x, top: key.y * unit.y, width: key.width * unit.x, height: key.height * unit.y)
	}

	private func letters(_ model: KeyboardModel) -> [Key] { model.board.keys.filter { $0.kind == .character } }

	private func key(_ model: KeyboardModel, _ signal: String) throws -> Key {
		try XCTUnwrap(letters(model).first { model.value($0) == Signal.value(signal) }, signal)
	}

	// ======= Where they are =======

	func testATouchIsForTheKeyDrawnUnderIt() throws {
		let unit = BigKeysDrawnTests.unit
		for id in ["board-honeycomb", "board-wheel", "board-loops", "board-ergopti"] {
			for isLeft in [false, true] {
				let model = try model(id)
				model.setHand(isLeft: isLeft)
				let big = try XCTUnwrap(model.big?.board)
				for key in model.board.keys {
					let at = big.middle(key, area(key), unit: unit, isMirrored: isLeft)
					let found = try XCTUnwrap(model.key(at: at, area: area, unit: unit), "\(id), left \(isLeft): \(key)")
					XCTAssertTrue(found.x == key.x && found.y == key.y, "\(id), left \(isLeft): \(key) under \(found)")
				}
				XCTAssertNil(model.key(at: [-900, -900], area: area, unit: unit), "far from every key")
			}
		}
		XCTAssertNil(try model("azerty").key(at: [10, 10], area: area, unit: unit), "the usual keys have no such reach")
	}

	/// Each outline goes around the middle of its key and stays in its place.
	func testEachShapeGoesAroundItsKey() throws {
		let unit = BigKeysDrawnTests.unit
		var seen = Set<String>()
		for id in ["board-honeycomb", "board-wheel", "board-loops", "board-ergopti"] {
			let model = try model(id)
			let big = try XCTUnwrap(model.big?.board)
			for key in model.board.keys {
				let (area, middle) = (area(key), big.middle(key, area(key), unit: unit, isMirrored: false))
				XCTAssertEqual(big.isNarrow(key), id == "board-wheel" && isSector(big.outline(key, area, unit: unit, isMirrored: false)), "\(id): \(key)")
				switch big.outline(key, area, unit: unit, isMirrored: false) {
				case .rectangle: seen.insert("rectangle")
				case .disc(let center, let radius):
					seen.insert("disc")
					XCTAssertEqual(center, area.middle)
					XCTAssertEqual(radius, min(area.width, area.height) / 2)
				case .lines(let points):
					seen.insert("lines")
					XCTAssertEqual(points.count, 6)
					XCTAssertEqual(points.reduce(SIMD2<Float>(), +) / 6, middle, accuracy: BigKeysDrawnTests.slack)
					XCTAssertEqual(points.map(\.x).max()! - points.map(\.x).min()!, area.width, accuracy: BigKeysDrawnTests.slack)
					XCTAssertEqual(points.map(\.y).max()! - points.map(\.y).min()!, area.height, accuracy: BigKeysDrawnTests.slack)
				case .sector(let center, let outer, let inner, let from, let wide, let nearFrom, let near):
					seen.insert("sector")
					XCTAssertEqual(center, area.middle)
					XCTAssertTrue(inner > 0 && inner < outer)
					let away = middle - center
					let far = Float(Stroke.length(away.x, away.y))
					XCTAssertTrue(far > inner && far < outer, "\(key): \(far)")
					let angle = atan2(Double(away.y), Double(away.x))
					XCTAssertEqual((from + wide / 2 - angle).remainder(dividingBy: 2 * .pi), 0, accuracy: 0.01, "its letter is in its middle")
					XCTAssertEqual((nearFrom + near / 2 - angle).remainder(dividingBy: 2 * .pi), 0, accuracy: 0.01, "the inner arc too")
					XCTAssertGreaterThan(wide, 0)
					// The four in the middle end in a point, where no arc is left to see.
					if inner > 2 { XCTAssertLessThan(near, 0, "the inner arc comes back") }
				}
			}
		}
		XCTAssertEqual(seen, ["rectangle", "disc", "lines", "sector"])
	}

	private func isSector(_ outline: BigBoard.Outline) -> Bool {
		if case .sector = outline { return true }
		return false
	}

	/// The letters of the sides stand around the middle, on the side the finger goes to, and still in the key.
	func testTheLettersOfTheSidesStandWhereTheFingerGoes() throws {
		let unit = BigKeysDrawnTests.unit
		for id in ["board-honeycomb", "board-wheel", "board-loops", "board-ergopti"] {
			let model = try model(id)
			let big = try XCTUnwrap(model.big?.board)
			for key in letters(model) {
				let middle = big.middle(key, area(key), unit: unit, isMirrored: false)
				for side in BigBoard.sides.indices {
					let spot = big.spot(key, side, area(key), unit: unit, isMirrored: false)
					let angle = Double(side) * 2 * .pi / Double(BigBoard.sides.count)
					let toward = SIMD2(Float(sin(angle)), Float(-cos(angle)))
					let away = spot - middle
					XCTAssertGreaterThan(away.x * toward.x + away.y * toward.y, 0, "\(id): \(key), side \(side)")
					XCTAssertLessThanOrEqual(big.distance(key, area(key), unit: unit, isMirrored: false, to: spot), BigKeysDrawnTests.slack, "\(id): \(key), side \(side)")
				}
			}
			let space = try XCTUnwrap(model.board.keys.first { $0.kind == .space })
			XCTAssertEqual(big.spot(space, 2, area(space), unit: unit, isMirrored: false), area(space).middle, "Space has no side")
			XCTAssertEqual(big.outline(space, area(space), unit: unit, isMirrored: false), .rectangle)
		}
	}

	/// The side the finger means lights while it slides; a wave of the hand on the key, or a key without sides, means none.
	func testTheSideUnderTheFinger() throws {
		let model = try model("board-honeycomb")
		let key = try XCTUnwrap(letters(model).first { model.value($0) == "." })
		var slid = Stroke(x: 0, y: 0, least: 20)
		slid.to(x: 40, y: 0)
		XCTAssertEqual(model.side(key, slid), 2)
		XCTAssertNil(model.side(key, Stroke(x: 0, y: 0, least: 20)))
		let space = try XCTUnwrap(model.board.keys.first { $0.kind == .space })
		XCTAssertNil(model.side(space, slid))
		let usual = try self.model("azerty")
		XCTAssertNil(usual.side(usual.board.keys[0], slid))
		XCTAssertNil(usual.drawn(usual.board.keys[0], side: 2))
		XCTAssertFalse(usual.isLit(usual.board.keys[0]))
		XCTAssertNil(usual.spoken(usual.board.keys[0]))
	}

	func testAKeyOfAnotherKindIsNoBigKey() throws {
		let field = Field()
		let model = try model("board-honeycomb", field)
		let space = try XCTUnwrap(model.board.keys.first { $0.kind == .space })
		model.press(space, .side(nil), time: 1)
		let usual = try self.model("azerty", field)
		usual.press(try XCTUnwrap(letters(usual).first), .side(nil), time: 1)
		XCTAssertEqual(field.before, "", "only a letter of a board of big keys has such a gesture")
	}

	/// The word engine reads slips from the places of the letters, those of the sides included.
	func testTheLettersNearEachOther() throws {
		let big = try model("board-honeycomb").neighbours
		let letters = Set(big.map(\.letter))
		XCTAssertTrue("abcdefghijklmnopqrstuvwxyz ".utf16.allSatisfy(letters.contains))
		let usual = try model("azerty").neighbours
		let (a, z) = (try XCTUnwrap(usual.first { $0.letter == "a".utf16.first! }), try XCTUnwrap(usual.first { $0.letter == "z".utf16.first! }))
		XCTAssertEqual(z.left - a.left, 1, accuracy: 0.01)
	}

	// ======= What they show and say =======

	func testWhatEachSignalShowsAndSays() throws {
		func said(_ id: String, _ signal: String) throws -> [String?] {
			let shown = try self.model(id)
			let key = try self.key(shown, signal)
			return [shown.drawn(key), shown.spoken(key)]
		}
		XCTAssertEqual(try said("board-morse-two", "."), ["·", "Point"])
		XCTAssertEqual(try said("board-morse-two", "-"), ["–", "Trait"])
		XCTAssertEqual(try said("board-morse-one", "_"), ["·  –", Texts.Morse.key])
		XCTAssertEqual(try said("board-braille", "1"), ["1", "Point 1"])
		XCTAssertEqual(try said("board-loops", "@"), ["↻", Texts.Loops.circle.with("what", Texts.Signs.letter)])
		XCTAssertEqual(try said("board-pen", "~"), ["a b c", Texts.Pen.zone.with("what", Texts.Signs.letter)])
		XCTAssertEqual(Signal.drawn(Signal.value("#")), "1 2 3")
		XCTAssertEqual(Signal.spoken(Signal.value("#")), Texts.Pen.zone.with("what", Texts.Signs.digit))
		XCTAssertEqual(Signal.spoken(Signal.value("%")), Texts.Loops.circle.with("what", Texts.Signs.digitOrSign))
		XCTAssertFalse(Signal.isOne(nil))
		let model = try self.model("board-twelve")
		let group = try XCTUnwrap(letters(model).first { model.value($0).map(Group.isOne) == true && model.certain($0) == ["a", "b", "c"] })
		XCTAssertEqual(model.drawn(group), "A B C")
		XCTAssertEqual(model.spoken(group), "a, b, c")
		XCTAssertEqual(model.happening(group), .letter, "which one it writes is not known yet")
		XCTAssertFalse(Group.isOne(nil))
	}

	/// Each finger of the chords shows the letter it writes alone, and says its own name too.
	func testTheFingersOfTheChords() throws {
		let field = Field()
		let model = try model("board-chords", field)
		var names = Set<String>()
		for key in letters(model) {
			let shown = try XCTUnwrap(model.drawn(key))
			field.before = ""
			model.press(together: [key])
			XCTAssertEqual(field.before, shown)
			let said = try XCTUnwrap(model.spoken(key))
			XCTAssertTrue(said.hasPrefix("\(shown), "), said)
			names.insert(String(said.dropFirst(shown.count + 2)))
		}
		XCTAssertEqual(names.count, letters(model).count, "no two fingers have one name")
		XCTAssertEqual(model.big?.drawn("a"), nil)
		XCTAssertEqual(model.big?.spoken("a"), nil)
		XCTAssertEqual(model.big?.drawn(Signal.value("99")), "", "fingers that write nothing alone")
	}

	/// A screen reader leaves the touches to a key that asks for the fingers themselves.
	func testTheKeysThatNeedFingers() throws {
		for (id, needs) in [
			("board-pen", true), ("board-loops", true), ("board-braille", true), ("board-chords", true), ("board-morse-one", true),
			("board-morse-two", false), ("board-honeycomb", false),
		] {
			let model = try model(id)
			let big = try XCTUnwrap(model.big)
			XCTAssertEqual(letters(model).contains { big.needsFingers(model.value($0)) }, needs, id)
			XCTAssertFalse(big.needsFingers(nil))
			XCTAssertNil(big.area(nil))
			let areas = letters(model).compactMap { big.area(model.value($0)) }
			XCTAssertEqual(areas.isEmpty, id != "board-pen" && id != "board-loops", id)
		}
	}

	func testTheFaceOfTheLoops() throws {
		let model = try model("board-loops")
		let big = try XCTUnwrap(model.big)
		let center = SIMD2<Float>(100, 80)
		let face = try XCTUnwrap(big.face(center: center, half: 60, rest: 12))
		guard case .loops(let ring)? = big.area(Signal.value("@")) else { return XCTFail("no loops") }
		XCTAssertEqual(face.ring.sides, ring.sides)
		XCTAssertEqual(face.lines.count, ring.sides)
		func far(_ point: SIMD2<Float>) -> Float { Float(Stroke.length(point.x - center.x, point.y - center.y)) }
		for line in face.lines {
			XCTAssertEqual(far(line.from), 12, accuracy: 0.01)
			XCTAssertEqual(far(line.to), 60, accuracy: 0.01)
		}
		let (small, large) = (face.letters("\u{3}@", isCapital: false), face.letters("\u{3}@", isCapital: true))
		XCTAssertEqual(small.count, ring.sides * ring.turns)
		XCTAssertEqual(large.map(\.text), small.map { Casing.upper($0.text) })
		XCTAssertNotEqual(large.map(\.text), small.map(\.text))
		XCTAssertEqual(small.filter(\.isStraight).count, ring.sides, "one loop of each side goes straight out and back")
		for letter in small {
			XCTAssertTrue(far(letter.at) > 12 && far(letter.at) < 60, letter.text)
			XCTAssertGreaterThan(letter.size, 0)
		}
		XCTAssertEqual(Set(small.map { "\($0.at)" }).count, small.count, "no letter over another")
		XCTAssertTrue(face.chosenSize > small.map(\.size).max()! && face.ringRadius > 0)
		XCTAssertNil(try self.model("board-pen").big?.face(center: center, half: 60, rest: 12))
	}

	func testTheGuideOfEachWay() throws {
		XCTAssertEqual(try Fixtures.layout("board-honeycomb").big?.guide.count, 0, "its keys show their letters")
		XCTAssertEqual(try Fixtures.layout("board-pen").big?.guide.first?.how, Texts.Pen.how)
	}

	// ======= What the screen is told =======

	private final class Screen: BigKeysScreen {
		var told: [String] = []
		func bigKeysChanged() { told.append("changed") }
		func bigKeysLit() { told.append("lit") }
		func bigKeysRefused() { told.append("refused") }
		func bigKeysSound(_ milliseconds: Int) { told.append("sound \(milliseconds)") }
	}

	func testEachSignalIsHeardWhenAsked() throws {
		let (screen, field) = (Screen(), Field())
		let model = try model("board-morse-two", field) { $0["morseSound"] = .flag(true) }
		model.screen = screen
		model.press(try key(model, "."), .side(nil), time: 1)
		model.press(try key(model, "-"), .side(nil), time: 1)
		XCTAssertEqual(screen.told, ["sound \(Tuning.Morse.beep)", "sound \(3 * Tuning.Morse.beep)"])
		clock.pass(5000)
		XCTAssertEqual(field.before, "a")
		XCTAssertEqual(screen.told.last, "changed")
		for _ in 0..<20 { model.press(try key(model, "-"), .side(nil), time: 1) }
		XCTAssertTrue(screen.told.contains("refused"), "no letter is that long")
		XCTAssertEqual(field.before, "a")
		let quiet = try self.model("board-morse-two")
		let other = Screen()
		quiet.screen = other
		quiet.press(try key(quiet, "."), .side(nil), time: 1)
		XCTAssertEqual(other.told, [])
	}

	func testNothingIsLitWithoutARow() {
		var told = 0
		let scan = Scan(step: 100, pause: HandClock(), rows: { [] }) { told += 1 }
		scan.start()
		XCTAssertFalse(scan.isRunning)
		XCTAssertNil(scan.press())
		XCTAssertGreaterThan(told, 0)
	}

	// ======= What waits =======

	/// Backspace takes the last key of a word back, then its only one, and erases a letter once the word is elsewhere.
	func testBackspaceOnKeysOfSeveralLetters() throws {
		let field = Field()
		let model = try model("board-twelve", field, Fixtures.words())
		let back = try XCTUnwrap(model.board.keys.first { $0.kind == .back })
		let group = try XCTUnwrap(letters(model).first { model.certain($0) == ["a", "b", "c"] })
		model.press(group, .side(nil), time: 1)
		let one = field.before
		XCTAssertNotEqual(one, "")
		model.press(group, .side(nil), time: 5)
		XCTAssertNotEqual(field.before, one)
		_ = model.press(back, time: 6)
		XCTAssertEqual(field.before, one)
		_ = model.press(back, time: 7)
		XCTAssertEqual(field.before, "")
		XCTAssertEqual(model.tips(), model.typist.tips(), "no key waits")
		model.press(group, .side(nil), time: 9)
		field.before = "mot"
		_ = model.press(back, time: 10)
		XCTAssertEqual(field.before, "mo")
	}

	/// The application may take its field back between two touches.
	func testAFieldThatIsGone() throws {
		var gone: Field? = Field()
		let model = try model("board-twelve", gone!, Fixtures.words())
		gone = nil
		let group = try XCTUnwrap(letters(model).first { model.certain($0) == ["a", "b", "c"] })
		model.press(group, .side(nil), time: 1)
		XCTAssertEqual(model.tips(), model.typist.tips(), "nothing was written")
	}

	/// What the big keys wait for goes when another key follows; without anything, that key does what it always does.
	func testAnotherKeyFollows() throws {
		for id in ["board-loops", "board-morse-two", "board-pen", "board-chords", "board-honeycomb"] {
			let field = Field()
			let model = try model(id, field)
			XCTAssertEqual(model.big?.isInking, false, id)
			XCTAssertEqual(model.tips(), model.typist.tips(), id)
			_ = model.press(try XCTUnwrap(model.board.keys.first { $0.kind == .space }), time: 1)
			XCTAssertEqual(field.before, " ", id)
		}
	}

	func testTheBarSaysTheDigitThatWaits() throws {
		let field = Field()
		let model = try model("board-braille", field) { $0["braillePause"] = .number(600) }
		for dots in ["6", "126"] {
			model.press(together: try dots.map { try key(model, String($0)) })
			XCTAssertEqual(model.big?.offers, [dots == "126" ? "1 2 6   2" : "6"])
			clock.pass(5000)
			XCTAssertEqual(model.big?.offers, ["Chiffres"], "the number goes on")
		}
		XCTAssertEqual(field.before, "2")
	}

	// ======= Lines drawn =======

	func testALineIsReadByItsShapeAlone() throws {
		XCTAssertNil(PenDrawing.features([]))
		XCTAssertNil(PenDrawing.features([[[3, 3], [3, 3]]]), "a point")
		let line: [SIMD2<Float>] = [[0, 0], [10, 10], [20, 0]]
		let read = try XCTUnwrap(PenDrawing.features([line]))
		XCTAssertEqual(PenDrawing.features([[line[0], line[0], line[1], line[1], line[2]]]), read, "a finger that rests draws nothing")
		XCTAssertNotEqual(PenDrawing.features([line.reversed()]), read)
	}

	func testADamagedNetIsRefused() throws {
		func net(_ scales: String, _ bias: String, _ weights: [UInt8]) throws -> PenNet {
			func layer(_ scales: String, _ bias: String, _ weights: [UInt8]) -> String {
				#"{"scales":\#(scales),"bias":\#(bias),"weights":"\#(Data(weights).base64EncodedString())"}"#
			}
			let (first, second) = (layer(scales, bias, weights), layer("[1,1]", "[0,0]", [1, 0, 0, 1]))
			return try JSONDecoder().decode(PenNet.self, from: Data(#"{"letters":"a","digits":"1","first":\#(first),"second":\#(second)}"#.utf8))
		}
		XCTAssertEqual(try net("[1,2]", "[1,0]", [1, 2, 255, 0]).scores([1, 2]), [0, 4])
		for wrong in [("[1,2]", "[1]", 4), ("[]", "[]", 0), ("[1,2]", "[1,0]", 3)] {
			XCTAssertThrowsError(try net(wrong.0, wrong.1, [UInt8](repeating: 1, count: wrong.2))) {
				XCTAssertTrue("\($0)".hasPrefix("a layer of the drawn letters has"), "\($0)")
			}
		}
	}

	private final class Host: WayHost {
		var said = ""
		func wrote(_ text: String) { said += text }
		func refused() { said += "✗" }
		func ended() {}
		func sounds(_ milliseconds: Int) {}
	}

	/// Letters that look as likely are read in the order of the net, and those the words ask for come before.
	func testLettersThatLookAlike() throws {
		let line: [SIMD2<Float>] = [[0, 0], [10, 10], [20, 0]]
		let inputs = try XCTUnwrap(PenDrawing.features([line])).count
		func layer(_ outputs: Int, _ inputs: Int) -> [String: Any] {
			[
				"scales": [Int](repeating: 1, count: outputs), "bias": [Int](repeating: 0, count: outputs),
				"weights": Data(count: inputs * outputs).base64EncodedString(),
			]
		}
		let json = try JSONSerialization.data(withJSONObject: ["letters": "cab", "digits": "21", "first": layer(1, inputs), "second": layer(5, 1)])
		let net = try JSONDecoder().decode(PenNet.self, from: json)
		func read(_ set: String, _ likely: [String: Float]) -> String {
			let (host, clock) = (Host(), HandClock())
			let pen = Pen(net, silence: 100, pause: clock, likely: { likely }, host: host)
			pen.takes(set, line)
			clock.pass(100)
			return host.said
		}
		XCTAssertEqual(read("~", [:]), "c")
		XCTAssertEqual(read("~", ["b": 0.9, "a": 0.1]), "b")
		XCTAssertEqual(read("#", ["1": 0.9]), "2", "the words say nothing of digits")
	}

	// ======= The two hands =======

	/// What each thumb learned is kept, whichever hand types when it is saved.
	func testTheThumbsAreSavedFromEitherHand() throws {
		let model = try model("board-honeycomb")
		func slide(_ x: Float) throws {
			let key = try XCTUnwrap(letters(model).first { model.value($0) == "." })
			for _ in 0..<40 {
				var stroke = Stroke(x: 0, y: 0, least: 20)
				stroke.to(x: x, y: 12)
				model.press(key, .stroke(stroke, held: 50), time: 1)
			}
		}
		model.setHand(isLeft: true)
		try slide(-40)
		let left = model.thumbs[true].of(6)
		XCTAssertNotEqual(left, 0)
		XCTAssertEqual(model.thumbs[false].of(2), 0)
		func kept() throws -> Thumbs { try JSONDecoder().decode(Thumbs.self, from: JSONEncoder().encode(model.thumbs)) }
		XCTAssertEqual(try kept()[true].of(6), left, accuracy: 0.001)
		XCTAssertEqual(try kept()[false].of(2), 0)
		model.setHand(isLeft: false)
		try slide(40)
		let right = model.thumbs[false].of(2)
		XCTAssertNotEqual(right, 0)
		XCTAssertEqual(try kept()[true].of(6), left, accuracy: 0.001)
		XCTAssertEqual(try kept()[false].of(2), right, accuracy: 0.001)
	}

	/// The sides are named as the finger sees them: under the left hand the board is as in a mirror.
	func testTheSidesInAMirror() throws {
		let model = try model("board-honeycomb")
		let big = try XCTUnwrap(model.big?.board)
		let key = try XCTUnwrap(letters(model).first)
		let code = try XCTUnwrap(key.code)
		XCTAssertEqual((0..<8).map { big.side(key, $0, isMirrored: false) }, BigBoard.sides.map { code + $0 })
		let space = try XCTUnwrap(model.board.keys.first { $0.kind == .space })
		XCTAssertTrue((0..<8).allSatisfy { big.value(big.side(space, $0, isMirrored: false), [], in: model.typist.layout) == nil }, "Space has none")
		XCTAssertEqual((0..<8).map { big.side(key, $0, isMirrored: true) }, ["n", "nw", "w", "sw", "s", "se", "e", "ne"].map { code + $0 })
	}

	/// A saved text may hold a board with a sector that says nothing of itself: it has no width, and nothing else breaks.
	func testASectorThatSaysNothing() throws {
		let json = #"{"name":"X","rows":{"k0":["a"]},"dead":{},"board":{"columns":4,"rows":4,"row":50,"most":80,"keys":[{"x":0,"y":0,"w":4,"h":4,"shape":"sector"}]}}"#
		let big = try XCTUnwrap(Layout(id: "x", json: Data(json.utf8)).big)
		let key = Key(kind: .character, code: "k0", text: nil, x: 0, y: 0, width: 4)
		let area = Area(left: 0, top: 0, width: 200, height: 200)
		guard case .sector(_, let outer, _, _, let wide, _, _) = big.outline(key, area, unit: [50, 50], isMirrored: false) else {
			return XCTFail("no sector")
		}
		XCTAssertEqual(outer, 100)
		XCTAssertLessThanOrEqual(wide, 0)
		XCTAssertEqual(big.distance(key, area, unit: [50, 50], isMirrored: false, to: [100, 50]), 0, accuracy: 0.01, "straight above its middle")
		XCTAssertGreaterThan(big.distance(key, area, unit: [50, 50], isMirrored: false, to: [150, 100]), 50)
	}

	/// The big keys that outlive their keyboard light nothing.
	func testBigKeysWithoutTheirKeyboard() throws {
		var model: KeyboardModel? = try self.model("board-scan")
		let big = try XCTUnwrap(model?.big)
		model = nil
		big.scan?.start()
		XCTAssertEqual(big.scan?.isRunning, false)
	}

	/// A keyboard that is only shown never writes by itself.
	func testAPauseThatNeverEnds() {
		let pause = NoPause()
		pause.wait(0) { XCTFail("called back") }
		pause.stop()
	}
}

private func XCTAssertEqual(_ a: SIMD2<Float>, _ b: SIMD2<Float>, accuracy: Float, file: StaticString = #filePath, line: UInt = #line) {
	XCTAssertLessThanOrEqual(Float(Stroke.length(a.x - b.x, a.y - b.y)), accuracy, "\(a) is not \(b)", file: file, line: line)
}
