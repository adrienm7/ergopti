// apps/ergoptia/src/ios/tests/unit/BigKeysTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The boards of big keys in the keyboard: what they write, what they wait for, and what the bar and the light do.
final class BigKeysTests: XCTestCase {
	private static let letters = "abcdefghijklmnopqrstuvwxyz".map(String.init)
	private static let slide: Float = 20
	private static let width = 390.0
	private static let slack: Float = 0.01

	private var clock = HandClock()
	private var time = 0.0

	private static func ids() throws -> [String] {
		try FileManager.default.contentsOfDirectory(atPath: Fixtures.resources.appendingPathComponent("layouts").path)
			.map { $0.replacingOccurrences(of: ".json", with: "") }.filter { try Fixtures.layout($0).big != nil }.sorted()
	}

	private func model(_ id: String, _ field: Field, _ words: WordService? = nil, _ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		clock = HandClock()
		let model = try Fixtures.model(field, words, pause: clock) {
			$0.layout = id
			$0["caps"] = .flag(false)
			change(&$0)
		}
		model.setWidth(BigKeysTests.width, centerMargin: 0)
		model.start(.text)
		return model
	}

	private func key(_ model: KeyboardModel, _ kind: KeyKind) throws -> Key { try XCTUnwrap(model.board.keys.first { $0.kind == kind }, "\(kind)") }

	/// The key that writes a value, or a group with it.
	private func key(_ model: KeyboardModel, writing value: String) throws -> Key {
		try XCTUnwrap(
			model.board.keys.first {
				let own = model.value($0)
				return own == value || own == Signal.value(value) || Group.isOne(own) && Group.letters(own!).contains(value)
			}, value)
	}

	private func press(_ model: KeyboardModel, _ kind: KeyKind) throws {
		time += 1
		_ = model.press(try key(model, kind), time: time)
	}

	/// A touch, or a slide to a side; there and back, it asks for the capital.
	private func stroke(_ model: KeyboardModel, _ key: Key, to side: Int? = nil, comesBack: Bool = false, held: Int = 50) {
		time += 0.2
		var stroke = Stroke(x: 0, y: 0, least: BigKeysTests.slide)
		if let side {
			let angle = Float(side) * 2 * .pi / Float(BigBoard.sides.count)
			for far in [1, 2] + (comesBack ? [1, 0] : []) as [Float] {
				stroke.to(x: far * BigKeysTests.slide * sin(angle), y: -far * BigKeysTests.slide * cos(angle))
			}
		}
		model.press(key, .stroke(stroke, held: held), time: time)
	}

	private func type(_ model: KeyboardModel, _ text: String) throws { for letter in text { stroke(model, try key(model, writing: String(letter))) } }

	// ======= Every board =======

	func testEveryBoardFitsAndHasWhatTypingNeeds() throws {
		let ids = try BigKeysTests.ids()
		XCTAssertGreaterThanOrEqual(ids.count, 15)
		for id in ids {
			let big = try XCTUnwrap(Fixtures.layout(id).big)
			for (gap, isMirrored) in [(Float(0), false), (3, false), (0, true)] {
				let board = Board.big(big, gap: big.isHalved ? gap : 0, isMirrored: isMirrored, needsGlobe: true)
				for key in board.keys {
					XCTAssertTrue(
						key.x >= -BigKeysTests.slack && key.y >= 0 && key.x + key.width <= board.width + BigKeysTests.slack
							&& key.y + key.height <= board.height + BigKeysTests.slack, "\(id): \(key)")
				}
				let kinds = Set(board.keys.map(\.kind))
				for kind in [KeyKind.space, .back, .enter, .globe, .character] { XCTAssertTrue(kinds.contains(kind), "\(id): \(kind)") }
				// The middle of every key is that key's alone.
				let unit = SIMD2<Float>(60, 60)
				func area(_ key: Key) -> Area { Area(left: key.x * 60, top: key.y * 60, width: key.width * 60, height: key.height * 60) }
				for key in board.keys {
					let middle = big.middle(key, area(key), unit: unit, isMirrored: isMirrored)
					let near = board.keys.min { a, b in
						big.distance(a, area(a), unit: unit, isMirrored: isMirrored, to: middle)
							< big.distance(b, area(b), unit: unit, isMirrored: isMirrored, to: middle)
					}
					XCTAssertTrue(near?.x == key.x && near?.y == key.y, "\(id): \(key) under \(String(describing: near))")
				}
			}
		}
	}

	func testEveryLetterIsWrittenByItsGestureUnderBothHands() throws {
		for id in try BigKeysTests.ids() {
			let big = try XCTUnwrap(Fixtures.layout(id).big)
			if big.signals != nil {
				let known = Set(big.guide.map(\.text))
				XCTAssertEqual(BigKeysTests.letters.filter { !known.contains($0) }, [], id)
				continue
			}
			for isLeft in [false, true] {
				let field = Field()
				let model = try model(id, field)
				model.setHand(isLeft: isLeft)
				var written = Set<String>()
				for key in model.board.keys where key.kind == .character {
					if let value = model.value(key), Group.isOne(value) {
						written.formUnion(model.certain(key))
						continue
					}
					for side in [nil] + BigBoard.sides.indices.map(Optional.some) {
						let shown = side.map { model.drawn(key, side: $0)?.text } ?? model.drawn(key)
						guard let shown, shown.count == 1, shown.first!.isLetter else { continue }
						model.start(.address)
						field.before = ""
						stroke(model, key, to: side)
						XCTAssertEqual(field.before, shown, "\(id), left \(isLeft)")
						field.before = ""
						model.press(key, .side(side), time: time)
						XCTAssertEqual(field.before, shown, "\(id), a screen reader, left \(isLeft)")
						written.insert(field.before)
					}
				}
				XCTAssertEqual(BigKeysTests.letters.filter { !written.contains($0) }, [], id)
			}
		}
	}

	func testASlideThereAndBackIsACapitalAndAltGrIsADigit() throws {
		let field = Field()
		let model = try model("board-honeycomb", field)
		let key = try key(model, writing: ".")
		stroke(model, key, to: 2, comesBack: true)
		XCTAssertEqual(field.before, "É")
		var still = Stroke(x: 0, y: 0, least: BigKeysTests.slide)
		still.to(x: 1, y: 1)
		model.press(key, .stroke(still, held: 600), on: .altgr, time: 9)
		XCTAssertEqual(field.before, "É1")
	}

	func testTheGlobeTakesAPartOfSpace() throws {
		let model = try model("board-ergopti", Field())
		let whole = try key(model, .space)
		model.setNeedsGlobe(true)
		let (globe, space) = (try key(model, .globe), try key(model, .space))
		XCTAssertEqual(globe.x, whole.x)
		XCTAssertEqual(globe.width + space.width, whole.width, accuracy: BigKeysTests.slack)
		XCTAssertEqual(space.x, globe.x + globe.width, accuracy: BigKeysTests.slack)
	}

	// ======= Signals =======

	func testASilenceEndsAMorseLetterAndTheBarSaysWhatWaits() throws {
		let field = Field()
		let model = try model("board-morse-one", field)
		let key = try XCTUnwrap(model.board.keys.first { $0.kind == .character })
		stroke(model, key, held: 80)
		XCTAssertTrue(model.tips().allSatisfy { $0.kind == .signals })
		XCTAssertFalse(model.tips().isEmpty)
		model.take(model.tips()[0])
		stroke(model, key, held: 400)
		XCTAssertEqual(field.before, "")
		clock.pass(900)
		XCTAssertEqual(field.before, "a")
		stroke(model, key, held: 400)
		try press(model, .back)
		XCTAssertEqual(field.before, "a", "the signal goes, not the letter")
		try press(model, .back)
		XCTAssertEqual(field.before, "")
		stroke(model, key, held: 80)
		try press(model, .space)
		XCTAssertEqual(field.before, "e ", "another key ends the letter")
	}

	func testNoSilenceRunsUnderAFinger() throws {
		let field = Field()
		let model = try model("board-morse-two", field)
		// A finger left before the board had a way to write: nothing waits.
		model.bigKeysTouched(false)
		stroke(model, try key(model, writing: "."))
		clock.pass(899)
		model.bigKeysTouched(true)
		clock.pass(2000)
		stroke(model, try key(model, writing: "-"), held: 2000)
		model.bigKeysTouched(false)
		clock.pass(899)
		XCTAssertEqual(field.before, "")
		clock.pass(1)
		XCTAssertEqual(field.before, "a")
	}

	func testShiftWaitsForTheLetterOfTheSignals() throws {
		let field = Field()
		let model = try model("board-morse-two", field)
		stroke(model, try key(model, writing: "-"))
		try press(model, .shift)
		clock.pass(900)
		XCTAssertEqual(field.before, "T")
		stroke(model, try key(model, writing: "-"))
		clock.pass(900)
		XCTAssertEqual(field.before, "Tt")
	}

	/// What a touch writes comes in capitals until the word ends, and so does the letter that only a silence makes.
	func testAWordInCapitalsHoldsForBigKeys() throws {
		var field = Field()
		var model = try model("board-morse-two", field)
		try press(model, .shift)
		try press(model, .star)
		for _ in 1...2 {
			stroke(model, try key(model, writing: "-"))
			clock.pass(900)
		}
		XCTAssertEqual(field.before, "TT")
		time += 60
		stroke(model, try key(model, writing: "-"))
		clock.pass(900)
		XCTAssertEqual(field.before, "TTt", "the pause ended it")
		field = Field()
		// The words of keys with several letters are found as before.
		model = try self.model("board-twelve", field, Fixtures.words())
		try press(model, .shift)
		try press(model, .star)
		try type(model, "bonjour")
		try press(model, .space)
		try type(model, "la")
		XCTAssertEqual(field.before, "BONJOUR la")
	}

	func testPointsPressedTogetherAreOneLetter() throws {
		let field = Field()
		let model = try model("board-braille", field)
		model.press(together: try ["1", "2", "5"].map { try key(model, writing: $0) })
		XCTAssertEqual(field.before, "h")
		let chords = try self.model("board-chords", field)
		chords.press(together: try ["4", "5"].map { try key(chords, writing: $0) })
		XCTAssertEqual(field.before, "hu")
	}

	func testALetterIsDrawnAndErased() throws {
		let field = Field()
		let model = try model("board-pen", field)
		let area = try key(model, writing: "~")
		let line: [SIMD2<Float>] = [[35, 0], [35, 85], [50, 97], [68, 90]]
		model.press(area, .landed, time: 1)
		model.press(area, .drew(line), time: 1)
		XCTAssertEqual(model.big?.isInking, true)
		XCTAssertEqual(model.tips().first?.label, "l")
		clock.pass(600)
		XCTAssertEqual(field.before, "l")
		XCTAssertEqual(model.big?.isInking, false)
		try press(model, .back)
		model.press(area, .drew(line), time: 2)
		clock.pass(600)
		XCTAssertNotEqual(field.before, "l", "read wrong once, it is not read the same again")
	}

	func testLoopsWriteWhileTheFingerStays() throws {
		let field = Field()
		let model = try model("board-loops", field) { $0["loopSpace"] = .flag(true) }
		let area = try key(model, writing: "@")
		for loop in [0, nil, 7] { model.press(area, .looped(loop), time: 1) }
		model.press(area, .lifted, time: 1)
		XCTAssertEqual(field.before.count, 3)
		XCTAssertEqual(field.before.last, " ")
	}

	func testAnotherFieldLetsGoOfWhatWaits() throws {
		let field = Field()
		let model = try model("board-morse-two", field)
		stroke(model, try key(model, writing: "."))
		model.start(.text)
		clock.pass(2000)
		XCTAssertEqual(field.before, "")
		stroke(model, try key(model, writing: "."))
		model.bigKeysLeave()
		clock.pass(2000)
		XCTAssertEqual(field.before, "")
	}

	// ======= Words of the keys =======

	func testKeysOfSeveralLettersFindTheWord() throws {
		let field = Field()
		let model = try model("board-twelve", field, Fixtures.words())
		try type(model, "bonjour")
		XCTAssertEqual(field.before, "bonjour")
		XCTAssertEqual(model.tips().first?.label, "bonjour")
		try press(model, .space)
		try type(model, "la")
		let other = try XCTUnwrap(model.tips().dropFirst().first)
		model.take(other)
		XCTAssertTrue(field.before.hasPrefix("bonjour \(other.label)"), field.before)
	}

	func testALongPressTellsALetterForCertain() throws {
		let field = Field()
		let model = try model("board-twelve", field, Fixtures.words())
		let key = try key(model, writing: "a")
		XCTAssertEqual(model.certain(key), ["a", "b", "c"])
		model.press(key, .certain("c"), time: 1)
		XCTAssertEqual(field.before, "c")
		XCTAssertEqual(model.certain(try self.key(model, .space)), [])
	}

	func testAPasswordIsSpelledWithoutWords() throws {
		let field = Field()
		let model = try model("board-twelve", field, Fixtures.words())
		model.start(.address)
		let key = try key(model, writing: "a")
		for time in [1, 1.3, 3] { model.press(key, .side(nil), time: time) }
		XCTAssertEqual(field.before, "ba")
	}

	// ======= One button =======

	/// Presses until the light is on this key, then on it.
	private func choose(_ model: KeyboardModel, _ wanted: Key) -> KeyboardModel.Chosen? {
		var chosen: KeyboardModel.Chosen?
		for _ in 0..<60 where chosen == nil {
			if model.isLit(wanted) { chosen = model.pressScan(time: 1) } else { clock.pass(1000) }
		}
		return chosen
	}

	func testOneButtonWritesAWordAndTakesAnOffer() throws {
		let field = Field()
		let model = try model("board-scan", field)
		XCTAssertNil(model.pressScan(time: 1), "the first press wakes the light")
		XCTAssertEqual(choose(model, try key(model, writing: "e")), .key(nil))
		XCTAssertEqual(field.before, "e")
		model.offered = [Tip(label: "elle", kind: .word, removed: "e")]
		model.big?.scan?.start()
		XCTAssertEqual(model.big?.scan?.lights(.tip(0)), true, "the offers come first")
		XCTAssertFalse(model.isLit(try key(model, writing: "e")))
		XCTAssertEqual(model.pressScan(time: 1), .tip(model.offered[0]))
	}

	func testTheLightStopsOutOfSight() throws {
		let model = try model("board-scan", Field())
		_ = model.pressScan(time: 1)
		let scan = try XCTUnwrap(model.big?.scan)
		XCTAssertTrue(scan.isRunning)
		model.show(.signs)
		XCTAssertFalse(scan.isRunning)
		XCTAssertNil(model.big)
	}

	// ======= Hands, sizes and settings =======

	func testTheThumbsAreLearnedForEachHand() throws {
		let model = try model("board-honeycomb", Field())
		let key = try key(model, writing: ".")
		XCTAssertFalse(model.thumbs.isChanged)
		for _ in 0..<40 {
			var stroke = Stroke(x: 0, y: 0, least: BigKeysTests.slide)
			stroke.to(x: 40, y: 12)
			model.press(key, .stroke(stroke, held: 50), time: 1)
		}
		XCTAssertTrue(model.thumbs.isChanged)
		XCTAssertGreaterThan(model.thumbs[false].of(2), 0.1)
		XCTAssertEqual(model.thumbs[true].of(2), 0)
		model.setHand(isLeft: true)
		model.press(try self.key(model, writing: "."), .side(2), time: 1)
		let kept = try JSONDecoder().decode(Thumbs.self, from: JSONEncoder().encode(model.thumbs))
		XCTAssertFalse(kept.isChanged)
		XCTAssertEqual(kept[false].of(2), model.thumbs[false].of(2), accuracy: 0.001)
	}

	func testTheRowsFollowTheHeightTheUserChose() throws {
		let board = try XCTUnwrap(Fixtures.layout("board-honeycomb").big)
		var settings = try Settings(SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8)))
		func height() -> Double { Sizes(settings, .narrow, isLying: false).rowHeight(of: board) }
		XCTAssertEqual(height(), Double(board.row))
		let usual = settings.number("heightFold")
		settings["heightFold"] = .number(usual + 6)
		XCTAssertEqual(height(), Double(board.row) * Double(usual + 6) / Double(usual), accuracy: 0.001)
	}

	func testTheSettingsOfAWayAreShownWithItsLayoutAlone() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		var settings = try Settings(catalog)
		func shown() -> [String] {
			let ways = ["morsePause", "morseDash", "morseSound", "brailleCode", "braillePause", "penPause", "loopSpace", "loopRest", "scanStep"]
			return catalog.pages.flatMap(\.rows).filter { ways.contains($0.id) && settings.shows($0) }.map(\.id)
		}
		XCTAssertEqual(shown(), [])
		for (layout, rows) in [
			("board-morse-one", ["morsePause", "morseDash", "morseSound"]), ("board-braille", ["brailleCode", "braillePause"]), ("board-pen", ["penPause"]),
			("board-loops", ["loopSpace", "loopRest"]), ("board-scan", ["scanStep"])
		] {
			settings.layout = layout
			XCTAssertEqual(shown(), rows)
		}
	}

	func testAScreenReaderSaysWhatAKeyDoes() throws {
		for (id, value) in [("board-morse-one", "_"), ("board-pen", "~"), ("board-loops", "@"), ("board-braille", "1"), ("board-chords", "4")] {
			let model = try model(id, Field())
			let key = try key(model, writing: value)
			XCTAssertFalse(try XCTUnwrap(model.spoken(key), id).unicodeScalars.contains { $0.value < 0x20 }, id)
			XCTAssertEqual(model.big?.needsFingers(model.value(key)), true, id)
		}
		let model = try model("board-twelve", Field())
		XCTAssertEqual(model.spoken(try key(model, writing: "a")), "a, b, c")
	}

	func testTheSoundOfASignalIsAFileThatPlays() {
		let sound = Wave.sound([770, 1336], milliseconds: 60)
		XCTAssertEqual(sound.prefix(4), Data("RIFF".utf8))
		XCTAssertEqual(sound.count, 44 + 2 * 960)
		XCTAssertEqual(Array(sound[4..<8]), [UInt8](withUnsafeBytes(of: UInt32(sound.count - 8).littleEndian) { Array($0) }))
	}

	/// A pause may end after the keyboard closed: its keys then open no Shift, and know no word.
	func testTheKeysMayOutliveTheirKeyboard() throws {
		let field = Field()
		var closing: KeyboardModel? = try model("board-braille", field)
		let keys = try XCTUnwrap(closing?.big)
		_ = closing?.press(try key(XCTUnwrap(closing), .shift), time: 1)
		XCTAssertEqual(keys.shift, .once)
		closing = nil
		XCTAssertEqual(keys.shift, .off)
		XCTAssertFalse(keys.isReady)
		XCTAssertEqual(keys.likely("bien"), 0)
	}
}
