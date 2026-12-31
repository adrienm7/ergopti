// apps/ergoptia/src/ios/tests/unit/AimsTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The areas that follow the fingers: what is learned, what never is, and what it changes.
final class AimsTests: XCTestCase {
	private let field = Field()

	private func model(_ touches: Data? = nil, _ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let model = try Fixtures.model(field, Fixtures.words(), touches: touches) {
			$0["caps"] = .flag(false)
			$0["reach"] = .number(0)
			$0["correct"] = .text("off")
			change(&$0)
		}
		start(model)
		return model
	}

	private func start(_ model: KeyboardModel, _ kind: FieldKind = .text) {
		field.before = ""
		model.start(kind)
	}

	private func key(_ model: KeyboardModel, _ letter: Character) -> Key {
		if letter == " " { return model.board.keys.first { $0.kind == .space }! }
		return model.board.keys.first { $0.kind == .character && $0.code.flatMap { model.typist.layout.value($0, []) } == String(letter) }!
	}

	/// Touches a letter this far from the middle of its key, as the screen does: the key is the one the model finds there.
	private func touch(_ model: KeyboardModel, _ letter: Character, _ dx: Float = 0, _ dy: Float = 0) throws {
		let aimed = key(model, letter)
		let (x, y) = (aimed.x + aimed.width / 2 + dx, aimed.y + aimed.height / 2 + dy)
		let found = try XCTUnwrap(model.key(atX: x, y: y, likely: [:]))
		_ = model.press(found, touch: (x, y), time: 0)
	}

	func testEveryAreaOfTheSharedCases() throws {
		struct Case: Decodable {
			struct Touch: Decodable {
				let code: String
				let dx, dy: Float
				let times: Int
			}
			let name: String
			let touches: [Touch]
			let areas: [String: [Float]]
		}
		let file = Fixtures.out.appendingPathComponent("cases/aims_vectors.json")
		struct Cases: Decodable { let cases: [Case] }
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: file)).cases
		XCTAssertGreaterThan(cases.count, 4)
		for item in cases {
			let aims = try Aims(kept: nil)
			aims.start(learns: true)
			func key(_ code: String) -> Key { Key(kind: .character, code: code, text: nil, x: 0, y: 0, width: 1) }
			for touch in item.touches {
				for _ in 0..<touch.times { aims.touch(key(touch.code), "e", x: 0.5 + touch.dx, y: 0.5 + touch.dy) }
			}
			aims.start(learns: true)
			for (code, area) in item.areas {
				let moved = aims.shift(key(code))
				XCTAssertEqual(moved.x, area[0], accuracy: 0.01, "\(item.name) \(code)")
				XCTAssertEqual(moved.y, area[1], accuracy: 0.01, "\(item.name) \(code)")
			}
		}
	}

	/// Clumsy fingers, always too far to the right, write better once the areas follow them; the drawn middle stays its own.
	func testTheKeysFollowTheFingers() throws {
		let model = try model()
		let said = "je voudrais savoir si tu viens demain soir avec nous "
		func write() throws -> Int {
			start(model)
			for letter in said { try touch(model, letter, letter == " " ? 0 : 0.6) }
			return zip(field.before, said).filter { $0 != $1 }.count
		}
		XCTAssertGreaterThan(try write(), 30, "too far, each letter is that of the next key")
		// The same fingers, near enough for their own keys to learn from them.
		for _ in 0..<3 {
			start(model)
			for _ in 0..<4 { for letter in "voudraisenm " { try touch(model, letter, letter == " " ? 0 : 0.4) } }
			for _ in 0..<100 { try touch(model, "e", 0.4) }
		}
		start(model)
		XCTAssertEqual(try write(), 0)
		for letter in "auvsntr" {
			start(model)
			try touch(model, letter, -0.22)
			XCTAssertEqual(field.before, String(letter))
		}
		// The words are judged from there too, and what was learned outlives the keyboard.
		XCTAssertGreaterThan(model.aims!.shift(key(model, "z")).x, 0.2)
		let kept = try model.aims!.encoded()
		let later = try self.model(kept)
		XCTAssertEqual(try model.aims!.encoded().count, kept.count)
		XCTAssertEqual(later.aims!.touches, model.aims!.touches)
		XCTAssertTrue(later.aims!.isReady)
		later.standing = "left"
		start(later)
		XCTAssertFalse(later.aims!.isReady, "one hand does not touch as two do")
		// A layout made from this one has its keys at the same places.
		later.standing = ""
		let usual = later.typist.layout
		let own = try OwnLayout(copy: usual, named: "Une", from: usual.id, held: [:], least: 1)
		later.use(try Layout(id: "own-une", json: own.json))
		XCTAssertTrue(later.aims!.isReady)
		later.use(try Layout(id: "own-deux", json: OwnLayout(copy: usual, named: "Deux", from: nil, held: [:], least: 1).json))
		XCTAssertFalse(later.aims!.isReady)
	}

	/// Nothing is learned from a field of digits, nor once switched off.
	func testNothingIsLearnedWhereNothingShouldBe() throws {
		XCTAssertNil(try model { $0["aims"] = .flag(false) }.aims)
		let model = try model { $0["pad"] = .flag(false) }
		start(model, .numbers(sign: nil))
		try touch(model, "e", 0.1)
		start(model)
		XCTAssertEqual(model.aims!.touches, 0)
		XCTAssertFalse(model.aims!.hasLearned)
	}

	/// Without the areas a key is where it is drawn, and a corrected word teaches nothing.
	func testTheKeysStayWhereTheyAreDrawn() throws {
		let model = try model {
			$0["aims"] = .flag(false)
			$0["correct"] = .text("auto")
		}
		for letter in "la mai" { try touch(model, letter) }
		try touch(model, "s", 0.6)
		for letter in "on " { try touch(model, letter) }
		XCTAssertEqual(field.before, "la maison ")
		start(model)
		try touch(model, "e", 0.6)
		XCTAssertNotEqual(field.before, "e")
	}

	/// The touches of a word are kept while its keyboard stays in its place, and are those of its letters alone.
	func testTheTouchesOfTheWord() throws {
		let aims = try Aims(kept: nil)
		func key(_ code: String, _ x: Float) -> Key { Key(kind: .character, code: code, text: nil, x: x, y: 0, width: 1) }
		let keys = ["a": key("KeyA", 0), "b": key("KeyB", 1), "c": key("KeyC", 2)]
		func typed(_ text: String) { for letter in text { aims.touch(keys[String(letter)] ?? key("Comma", 3), String(letter), x: 1, y: 0.5) } }
		aims.move(to: "here")
		aims.start(learns: true)
		typed("a")
		aims.move(to: "here")
		XCTAssertEqual(aims.touches, 0, "the same place: the word goes on")
		aims.move(to: "there")
		aims.move(to: "here")
		XCTAssertEqual(aims.touches, 1, "another place: the word is over")
		// The sign that ended it is no letter of it.
		typed("a,")
		aims.mend("a", into: "b", keys: keys)
		XCTAssertEqual(aims.spot("KeyB")?.count, 1)
		// Letters that nobody touched here, as those of a drawn word, prove nothing for the keys beside.
		typed("ca")
		aims.mend("ba", into: "bb", keys: keys)
		XCTAssertEqual(aims.spot("KeyB")?.count, 1)
		aims.mend("a", into: "b", keys: keys)
		XCTAssertEqual(aims.spot("KeyB")?.count, 1, "no touch waits")
	}

	/// An erased letter is no proof, and a corrected one is a proof for the key that was meant.
	func testLearnsWhatWasMeant() throws {
		let model = try model { $0["correct"] = .text("auto") }
		let aims = model.aims!
		func code(_ letter: Character) -> String { key(model, letter).code! }
		try touch(model, "e", 0.1)
		try touch(model, "u", 0.1)
		_ = model.press(model.board.keys.first { $0.kind == .back }!, time: 0)
		try touch(model, " ")
		XCTAssertEqual(aims.touches, 1)
		XCTAssertNil(aims.spot(code("u")))
		start(model)
		for letter in "la mai" { try touch(model, letter) }
		try touch(model, "s", 0.6)
		for letter in "on " { try touch(model, letter) }
		XCTAssertEqual(field.before, "la maison ")
		XCTAssertEqual(aims.spot(code("s"))?.x ?? 0, 0.6, accuracy: 0.02)
		XCTAssertEqual(aims.spot(code("n"))?.count, 1)
		// Two letters swapped are two touches of the right keys.
		start(model)
		for letter in "la maisno " { try touch(model, letter) }
		XCTAssertEqual(field.before, "la maison ")
		XCTAssertEqual(aims.spot(code("n"))?.count, 2)
		XCTAssertEqual(aims.spot(code("n"))?.x ?? 1, 0, accuracy: 0.02)
	}

	/// Without the areas, a key takes what falls on it and nothing of the fingers is kept.
	func testTheKeysStayWhereTheyAreDrawnOnceSwitchedOff() throws {
		let model = try model { $0["aims"] = .flag(false) }
		XCTAssertNil(model.aims)
		for letter in "la" { try touch(model, letter, 0.45) }
		try touch(model, " ")
		XCTAssertEqual(field.before, "la ")
	}

	/// The sign that ends a word is touched too: the word corrected begins before it.
	func testTheSignThatEndsAWordIsNoLetterOfIt() throws {
		let model = try model { $0["correct"] = .text("auto") }
		for letter in "la mai" { try touch(model, letter) }
		try touch(model, "s", 0.6)
		for letter in "on," { try touch(model, letter) }
		XCTAssertEqual(field.before, "la maison,")
		XCTAssertEqual(model.aims!.spot(key(model, "s").code!)?.x ?? 0, 0.6, accuracy: 0.02)
		XCTAssertEqual(model.aims!.spot(key(model, ",").code!)?.count, 1)
	}

	private func plainKey(_ letter: String, at x: Float) -> Key { Key(kind: .character, code: letter, text: nil, x: x, y: 0, width: 1) }

	/// The keyboard named again in the middle of a word: its touches still wait for the end of it.
	func testTheSamePlaceEndsNoWord() throws {
		let aims = try Aims(kept: nil)
		aims.start(learns: true)
		aims.move(to: "here")
		let touch = { aims.touch(self.plainKey("a", at: 0), "a", x: 0.5, y: 0.5) }
		touch()
		aims.move(to: "here")
		aims.erase()
		aims.settle()
		XCTAssertEqual(aims.touches, 0, "the letter was erased in time")
		touch()
		aims.move(to: "there")
		aims.move(to: "here")
		XCTAssertEqual(aims.touches, 1, "another place ends the word")
	}

	/// The application wrote a letter over one touched: from there on, nobody knows which touch meant which letter.
	func testAWordTheFingersDidNotTypeTeachesNothing() throws {
		let keys = ["s": plainKey("s", at: 0), "d": plainKey("d", at: 1)]
		for (typed, meant) in [("sd", 2), ("xd", 1)] {
			let aims = try Aims(kept: nil)
			aims.start(learns: true)
			aims.touch(keys["s"]!, "s", x: 0.9, y: 0.5)
			aims.touch(keys["d"]!, "d", x: 1.5, y: 0.5)
			aims.mend(typed, into: "dd", keys: keys)
			XCTAssertEqual(aims.spot("d")?.count, meant, typed)
			XCTAssertEqual(aims.spot("s")?.count, meant == 2 ? nil : 1, typed)
		}
	}
}
