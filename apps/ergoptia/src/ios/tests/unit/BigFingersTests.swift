// apps/ergoptia/src/ios/tests/unit/BigFingersTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The fingers on the big keys, from where they fall to what the text gets.
final class BigFingersTests: XCTestCase {
	/// Stands for the view: every key is a hundred points wide, and what the fingers did reaches the keyboard.
	private final class Host: BigFingersHost {
		static let side: Float = 100
		let model: KeyboardModel
		var said: [String] = []
		var draws = 0
		/// What waits for a long press, and whether it still does.
		var waiting: [(seconds: Double, then: () -> Void)?] = []
		private var time = 0.0

		init(_ model: KeyboardModel) { self.model = model }

		var width: Float { Float(model.board.width) * Host.side }
		let least = Host.side

		func area(_ key: Key) -> Area {
			Area(left: key.x * Host.side, top: key.y * Host.side, width: key.width * Host.side, height: key.height * Host.side)
		}

		func press(_ key: Key, _ gesture: BigGesture, on level: Layout.Level?) {
			switch gesture {
			case .stroke(_, let held): said.append("stroke \(held)\(level == .altgr ? " altgr" : "")")
			case .certain(let letter): said.append("certain \(letter)")
			case .side: said.append("side")
			case .landed: said.append("landed")
			case .drew(let line): said.append("drew \(line.count)")
			case .looped(let loop): said.append(loop == nil ? "looped too far" : "looped")
			case .lifted: said.append("lifted")
			}
			time += 1
			model.press(key, gesture, on: level, time: time)
		}

		func pressSpace(_ key: Key) { said.append("space") }
		func pressTogether(_ keys: [Key]) {
			said.append("together \(keys.count)")
			model.press(together: keys)
		}
		func moveCursor(by characters: Int) { said.append("cursor \(characters)") }
		func opened() { said.append("opened") }
		func redraw() { draws += 1 }

		func after(_ seconds: Double, _ then: @escaping () -> Void) -> () -> Void {
			let at = waiting.count
			waiting.append((seconds, then))
			return { [weak self] in self?.waiting[at] = nil }
		}

		/// The long press of the finger that fell last is over.
		func hold() { waiting.last??.then() }
	}

	private var clock = HandClock()

	private func board(_ id: String, _ field: Field = Field(), _ change: (inout Settings) -> Void = { _ in }) throws -> (BigFingers<Int>, Host) {
		clock = HandClock()
		let clock = clock
		let model = try Fixtures.model(field, nil, pause: clock) {
			$0.layout = id
			$0["caps"] = .flag(false)
			change(&$0)
		}
		model.setWidth(390, centerMargin: 0)
		model.start(.text)
		let host = Host(model)
		return (BigFingers(host, cursorStep: 10), host)
	}

	private func key(_ host: Host, _ what: (Key) -> Bool) throws -> Key { try XCTUnwrap(host.model.board.keys.first(where: what)) }

	/// The key that writes a value, or whose signal it is.
	private func key(_ host: Host, _ value: String) throws -> Key {
		try key(host) { host.model.value($0) == value || host.model.value($0) == Signal.value(value) }
	}

	private func middle(_ host: Host, _ key: Key) -> SIMD2<Float> { host.area(key).middle }

	// ======= Touches and slides =======

	func testATouchWritesWhenTheFingerLeaves() throws {
		let field = Field()
		let (fingers, host) = try board("board-ergopti", field)
		let key = try key(host) { $0.kind == .character && host.model.value($0)?.first?.isLetter == true }
		let letter = try XCTUnwrap(host.model.value(key))
		let at = middle(host, key)
		XCTAssertTrue(fingers.land(1, key, at, time: 5))
		XCTAssertNotNil(fingers.finger(on: key))
		XCTAssertEqual(host.waiting[0]?.seconds, Double(host.model.settings.number("hold")) / 1000)
		XCTAssertEqual(field.before, "")
		XCTAssertTrue(fingers.lift(1, at, time: 5.25))
		XCTAssertEqual(host.said, ["stroke 250"])
		XCTAssertEqual(field.before, letter)
		XCTAssertNil(fingers.finger(on: key))
		XCTAssertNil(host.waiting[0], "no long press comes after the finger left")
		XCTAssertGreaterThan(host.draws, 0)
	}

	func testOnlyTheKeysThatWriteAreItsOwn() throws {
		let (fingers, host) = try board("board-ergopti")
		XCTAssertFalse(fingers.land(1, try key(host) { $0.kind == .back }, SIMD2(0, 0), time: 0))
		XCTAssertFalse(fingers.move(1, [SIMD2(0, 0)]))
		XCTAssertFalse(fingers.lift(1, SIMD2(0, 0), time: 0))
		XCTAssertFalse(fingers.cancel(1))
		let (others, small) = try board(Settings.usualLayout)
		XCTAssertFalse(others.land(1, try key(small) { $0.kind == .character }, SIMD2(0, 0), time: 0), "no board of big keys")
		XCTAssertEqual(host.said + small.said, [])
	}

	/// Two thumbs overlap in a fast typing: the text follows the order they fell in, not the one they leave in.
	func testTheFirstFingerWritesFirst() throws {
		let field = Field()
		let (fingers, host) = try board("board-ergopti", field)
		let keys = host.model.board.keys.filter { $0.kind == .character && host.model.value($0)?.first?.isLetter == true }.prefix(2)
		let letters = keys.map { host.model.value($0)! }
		for (i, key) in keys.enumerated() { _ = fingers.land(i, key, middle(host, key), time: Double(i)) }
		_ = fingers.lift(1, middle(host, keys[keys.startIndex + 1]), time: 2)
		XCTAssertEqual(field.before, "", "the first one is still down")
		XCTAssertEqual(fingers.all.count, 2)
		_ = fingers.lift(0, middle(host, keys[keys.startIndex]), time: 3)
		XCTAssertEqual(field.before, letters.joined())
	}

	func testASlideEndsTheWaitOfALongPress() throws {
		let (fingers, host) = try board("board-ergopti")
		let key = try key(host) { $0.kind == .character && host.model.value($0)?.first?.isLetter == true }
		let at = middle(host, key)
		_ = fingers.land(1, key, at, time: 0)
		XCTAssertTrue(fingers.move(1, []), "the finger is known, and went nowhere")
		_ = fingers.move(1, [at + SIMD2(1, 0)])
		XCTAssertNotNil(host.waiting[0])
		_ = fingers.move(1, [at + SIMD2(Host.side, 0)])
		XCTAssertNil(host.waiting[0])
	}

	// ======= Long presses =======

	func testALongPressOpensAltGrWhereTheKeyHasIt() throws {
		let (fingers, host) = try board("board-ergopti")
		let own = host.model.board.keys.filter { $0.kind == .character && !Signal.isOne(host.model.value($0)) && host.model.certain($0).isEmpty }
		let rich = try XCTUnwrap(own.first { host.model.value($0, on: .altgr)?.isEmpty == false })
		_ = fingers.land(1, rich, middle(host, rich), time: 0)
		host.hold()
		XCTAssertEqual(fingers.finger(on: rich)?.level, .altgr)
		_ = fingers.lift(1, middle(host, rich), time: 1)
		XCTAssertEqual(host.said, ["opened", "stroke 1000 altgr"])
	}

	func testALongPressOnAKeyWithoutAltGrDoesNothing() throws {
		for id in try FileManager.default.contentsOfDirectory(atPath: Fixtures.resources.appendingPathComponent("layouts").path).sorted() where id.hasPrefix("board-") {
			let (fingers, host) = try board(id.replacingOccurrences(of: ".json", with: ""))
			let poor = host.model.board.keys.first {
				$0.kind == .character && !Signal.isOne(host.model.value($0)) && host.model.big?.area(host.model.value($0)) == nil
					&& host.model.certain($0).isEmpty && host.model.value($0, on: .altgr)?.isEmpty != false
			}
			guard let poor else { continue }
			_ = fingers.land(1, poor, middle(host, poor), time: 0)
			host.hold()
			XCTAssertNil(fingers.finger(on: poor)?.level)
			return XCTAssertEqual(host.said, [], "nothing opened")
		}
		XCTFail("no such key")
	}

	/// On a key of several letters, a long press lists them over the key, and the finger takes one.
	func testALongPressTellsTheLettersApart() throws {
		let field = Field()
		let (fingers, host) = try board("board-nine", field)
		let key = try key(host) { !host.model.certain($0).isEmpty }
		let (letters, at) = (host.model.certain(key), middle(host, key))
		_ = fingers.land(1, key, at, time: 0)
		host.hold()
		let list = fingers.list(try XCTUnwrap(fingers.finger(on: key)))
		XCTAssertEqual(list.width, 46 * Float(letters.count))
		XCTAssertGreaterThanOrEqual(list.left, 0)
		XCTAssertLessThanOrEqual(list.left + list.width, host.width)
		XCTAssertEqual(list.top, max(0, key.y * Host.side - 54 - 4))
		_ = fingers.move(1, [SIMD2(list.left + list.width + 50, at.y)])
		XCTAssertEqual(fingers.finger(on: key)?.chosen, letters.count - 1, "past the end is the last one")
		_ = fingers.move(1, [SIMD2(list.left - 50, at.y)])
		XCTAssertEqual(fingers.finger(on: key)?.chosen, 0)
		_ = fingers.lift(1, SIMD2(list.left + 46 * 1.5, at.y), time: 1)
		XCTAssertEqual(host.said, ["opened", "certain \(letters[1])"])
		XCTAssertEqual(field.before, letters[1])
	}

	// ======= Space =======

	func testSpaceWritesOrMovesTheCursor() throws {
		let (fingers, host) = try board("board-ergopti")
		let key = try key(host) { $0.kind == .space }
		let at = middle(host, key)
		_ = fingers.land(1, key, at, time: 0)
		_ = fingers.lift(1, at + SIMD2(4, 0), time: 1)
		XCTAssertEqual(host.said, ["space"])
		host.said = []
		_ = fingers.land(1, key, at, time: 0)
		_ = fingers.move(1, [at + SIMD2(35, 0)])
		_ = fingers.move(1, [at + SIMD2(36, 0)])
		_ = fingers.move(1, [at])
		_ = fingers.lift(1, at, time: 1)
		XCTAssertEqual(host.said, ["cursor 3", "cursor -3"], "back where it was, it still moved the cursor")
	}

	func testSpaceOnlyWritesWithoutTheSetting() throws {
		let (fingers, host) = try board("board-ergopti") { $0["glide"] = .flag(false) }
		let key = try key(host) { $0.kind == .space }
		_ = fingers.land(1, key, middle(host, key), time: 0)
		_ = fingers.lift(1, middle(host, key) + SIMD2(80, 0), time: 1)
		XCTAssertEqual(host.said, ["space"])
	}

	// ======= Loops =======

	func testALoopWritesWhileTheFingerGoesOn() throws {
		let field = Field()
		let (fingers, host) = try board("board-loops", field)
		let key = try key(host, "@")
		let (at, rest) = (middle(host, key), host.model.loopRest(in: host.area(key)))
		XCTAssertEqual(rest, min(key.width, key.height) * Host.side / 2 * Float(host.model.settings.number("loopRest")) / 100)
		_ = fingers.land(1, key, at, time: 0)
		XCTAssertTrue(host.waiting.isEmpty, "a finger may rest there")
		let far = at - SIMD2(0, rest * 2)
		_ = fingers.move(1, [far])
		XCTAssertEqual(fingers.finger(on: key)?.line, [at, far])
		XCTAssertEqual(host.said, [])
		_ = fingers.move(1, [at])
		XCTAssertEqual(host.said, ["looped"])
		XCTAssertEqual(fingers.finger(on: key)?.line, [at], "the next loop has a line of its own")
		XCTAssertEqual(field.before.count, 1)
		_ = fingers.lift(1, at, time: 1)
		XCTAssertEqual(host.said, ["looped", "lifted"])
	}

	func testIosTakesAFingerThatDrewALoop() throws {
		let (fingers, host) = try board("board-loops")
		let key = try key(host, "@")
		_ = fingers.land(1, key, middle(host, key), time: 0)
		XCTAssertTrue(fingers.cancel(1))
		XCTAssertEqual(host.said, [])
		XCTAssertTrue(fingers.all.isEmpty)
	}

	func testALoopLeftOpenWritesNothing() throws {
		let (fingers, host) = try board("board-loops")
		let key = try key(host, "@")
		let at = middle(host, key)
		_ = fingers.land(1, key, at, time: 0)
		_ = fingers.lift(1, at - SIMD2(0, 2 * host.model.loopRest(in: host.area(key))), time: 1)
		XCTAssertEqual(host.said, [])
	}

	// ======= Lines =======

	func testTheLinesOfALetterStayUntilItIsRead() throws {
		let (fingers, host) = try board("board-pen")
		let key = try key(host, "~")
		let at = middle(host, key)
		_ = fingers.land(1, key, at, time: 0)
		XCTAssertEqual(host.said, ["landed"])
		_ = fingers.move(1, [at + SIMD2(1, 0), at + SIMD2(20, 0), at + SIMD2(20, 20)])
		_ = fingers.lift(1, at + SIMD2(20, 20), time: 1)
		XCTAssertEqual(host.said, ["landed", "drew 3"], "a step of a point tells nothing")
		XCTAssertEqual(fingers.ink, [[at, at + SIMD2(20, 0), at + SIMD2(20, 20)]])
		fingers.dry()
		XCTAssertEqual(fingers.ink.count, 1, "the letter may have another line")
		clock.pass(10_000)
		let draws = host.draws
		fingers.dry()
		XCTAssertTrue(fingers.ink.isEmpty)
		XCTAssertEqual(host.draws, draws + 1)
		fingers.dry()
		XCTAssertEqual(host.draws, draws + 1, "nothing left to clear")
	}

	/// A call comes in the middle of a letter: the line it cuts still ends, or the letter would wait for ever.
	func testIosTakesAFingerThatDraws() throws {
		let (fingers, host) = try board("board-pen")
		let key = try key(host, "~")
		_ = fingers.land(1, key, middle(host, key), time: 0)
		XCTAssertTrue(fingers.cancel(1))
		XCTAssertEqual(host.said, ["landed", "drew 1"])
	}

	// ======= Several fingers =======

	func testTheKeysOfASignalAreOneCell() throws {
		let field = Field()
		let (fingers, host) = try board("board-braille", field)
		let keys = host.model.board.keys.filter { Signal.isOne(host.model.value($0)) }.prefix(2)
		for (i, key) in keys.enumerated() { _ = fingers.land(i, key, middle(host, key), time: 0) }
		_ = fingers.lift(0, middle(host, keys[keys.startIndex]), time: 1)
		XCTAssertEqual(host.said, [])
		_ = fingers.lift(1, middle(host, keys[keys.startIndex + 1]), time: 1)
		XCTAssertEqual(host.said, ["together 2"])
		XCTAssertTrue(fingers.all.isEmpty)
	}

	func testSpaceBesideTheCellsWritesAlone() throws {
		let (fingers, host) = try board("board-braille")
		let key = try key(host) { $0.kind == .space }
		_ = fingers.land(1, key, middle(host, key), time: 0)
		_ = fingers.lift(1, middle(host, key), time: 1)
		XCTAssertEqual(host.said, ["space"])
	}

	/// The keys that had lifted waited for the finger iOS took: they are no part of the next letter.
	func testACellThatIosCutsIsForgotten() throws {
		let (fingers, host) = try board("board-braille")
		let keys = host.model.board.keys.filter { Signal.isOne(host.model.value($0)) }.prefix(3)
		for (i, key) in keys.enumerated() { _ = fingers.land(i, key, middle(host, key), time: 0) }
		_ = fingers.lift(0, middle(host, keys[keys.startIndex]), time: 1)
		_ = fingers.cancel(1)
		XCTAssertEqual(fingers.all.count, 2, "one is still down")
		_ = fingers.cancel(2)
		XCTAssertTrue(fingers.all.isEmpty)
		XCTAssertEqual(host.said, [])
	}

	/// A finger that waited for the one iOS took writes at once.
	func testIosTakesTheFirstFinger() throws {
		let field = Field()
		let (fingers, host) = try board("board-ergopti", field)
		let keys = Array(host.model.board.keys.filter { $0.kind == .character && host.model.value($0)?.first?.isLetter == true }.prefix(2))
		for (i, key) in keys.enumerated() { _ = fingers.land(i, key, middle(host, key), time: 0) }
		_ = fingers.lift(1, middle(host, keys[1]), time: 1)
		_ = fingers.cancel(0)
		XCTAssertEqual(field.before, host.model.value(keys[1]))
		XCTAssertNil(host.waiting[0], "no long press comes for it")
	}
}
