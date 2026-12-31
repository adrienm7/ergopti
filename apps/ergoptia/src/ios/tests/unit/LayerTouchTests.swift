// apps/ergoptia/src/ios/tests/unit/LayerTouchTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The layer under the thumb: the space bar held by one finger, and what the others do meanwhile (LayerTouchTest.java).
final class LayerTouchTests: XCTestCase {
	private let field = Field()
	private var layers = LayerTouch<Int>()
	private var deeds = Deeds()
	private var book: LayerBook!
	private var model: KeyboardModel!
	private let thumb = 0
	private let other = 1

	override func setUpWithError() throws {
		let rules = try NavigationRules(json: Data(Fixtures.text("navigation.json").utf8))
		let words = try LayerVocabulary(json: Data(Fixtures.text("layer_vocabulary.json").utf8))
		let layer = HeldLayer(try Fixtures.text("layers/\(rules.file).toml"), rules: rules, words: words)
		book = LayerBook(layer: layer, signs: try ActionSigns(json: Data(Fixtures.text("action_icons.json").utf8)))
		try open()
	}

	private func open(_ change: (inout Settings) -> Void = { _ in }) throws {
		model = try Fixtures.model(field, nil) {
			$0["caps"] = .flag(false)
			change(&$0)
		}
		(layers, deeds) = (LayerTouch(), Deeds())
		layers.follow(model.board, version: model.boardVersion)
	}

	private func key(_ code: String) throws -> Key {
		try XCTUnwrap(model.board.keys.first { code == "Space" ? $0.kind == .space : $0.code == code }, code)
	}

	/// What the keyboard does for the steps of the layer.
	private func perform(_ steps: [LayerTouch<Int>.Step]) throws {
		for step in steps {
			switch step {
			case .shows: if layers.open != .none { deeds.forget() }
			case .taps: _ = model.press(try key("Space"), time: 0)
			case .types, .presses: _ = model.press(try key("KeyJ"), time: 0)
			case .plays(let deed, _):
				for action in deeds.play(deed) { if case .move(let by)? = model.act(action, time: 0) { field.move(by) } }
			}
		}
	}

	private func land(_ code: String, _ now: Int) throws -> Bool {
		let (steps, isTaken) = layers.land(other, try key(code), now, book.layer)
		try perform(steps)
		return isTaken
	}

	private func hold(_ now: Int) throws {
		XCTAssertTrue(layers.begin(thumb, try key("Space"), model.settings, now))
		try perform(layers.pass(now + 500, book.layer))
	}

	private func letGo(_ now: Int) throws { try perform(layers.lift(thumb, now, book.layer)) }

	/// The key that does an action.
	private func code(_ action: String) throws -> String {
		try XCTUnwrap(book.layer.codes.sorted().first { if case .act(action, _)? = book.layer.deed($0) { return true } else { return false } }, action)
	}

	func testATapWritesASpace() throws {
		XCTAssertTrue(layers.begin(thumb, try key("Space"), model.settings, 0))
		try letGo(60)
		XCTAssertEqual(field.before, " ")
		XCTAssertEqual(layers.open, .none)
	}

	/// The next letter lands before the space bar lifts: both are written, in the order they were struck.
	func testFastTypingNeverOpensTheLayer() throws {
		XCTAssertTrue(layers.begin(thumb, try key("Space"), model.settings, 0))
		XCTAssertFalse(try land("KeyJ", 120))
		XCTAssertEqual(field.before, " ")
		XCTAssertFalse(layers.has(thumb))
		XCTAssertFalse(layers.has(other))
		XCTAssertNil(layers.next)
	}

	func testASlowRollIsTypingToo() throws {
		try hold(0)
		XCTAssertEqual(layers.open, .navigation)
		XCTAssertTrue(try land("KeyJ", 600))
		try letGo(640)
		XCTAssertEqual(layers.open, .none)
		XCTAssertEqual(field.before, " " + (try XCTUnwrap(model.value(key("KeyJ")))))
	}

	func testTheHeldSpaceBarNavigates() throws {
		field.before = "un deux"
		try hold(0)
		XCTAssertTrue(try land(code("wordleft"), 600))
		try perform(layers.lift(other, 620, book.layer))
		XCTAssertEqual([field.before, field.after], ["un ", "deux"])
		try letGo(900)
		XCTAssertEqual(layers.open, .none)
		XCTAssertEqual(field.before, "un ")
	}

	/// The number row counts the next key.
	func testTheNumberRowCounts() throws {
		field.before = "abcdef"
		try hold(0)
		let three = try XCTUnwrap(book.layer.codes.first { book.layer.deed($0) == .count(3) })
		XCTAssertEqual(deeds.play(book.layer.deed(three)), [])
		XCTAssertEqual(deeds.times, 3)
		XCTAssertTrue(try land(code("left"), 700))
		try perform(layers.lift(other, 720, book.layer))
		XCTAssertEqual(field.before, "abc")
		XCTAssertEqual(deeds.times, 1)
		XCTAssertEqual(deeds.play(.act("undo", repeats: false), isAgain: true), [], "held, it comes once")
	}

	/// Pressed twice, the second time held: the layer stays without the finger, until the key is pressed again.
	func testTwoPressesKeepIt() throws {
		field.before = "ab"
		XCTAssertTrue(layers.begin(thumb, try key("Space"), model.settings, 0))
		try letGo(60)
		try hold(200)
		try letGo(800)
		XCTAssertEqual(field.before, "ab ", "the second press writes nothing")
		XCTAssertTrue(layers.isLocked)
		XCTAssertTrue(layers.isOpener(try key("Space")))
		XCTAssertTrue(try land(code("left"), 900))
		try perform(layers.lift(other, 950, book.layer))
		XCTAssertEqual(field.before, "ab")
		XCTAssertEqual(layers.open, .navigation)
		XCTAssertTrue(try land("Space", 1000))
		XCTAssertEqual(layers.open, .none)
		XCTAssertEqual(field.before, "ab")
	}

	/// As in a mirror, the key at the same distance of the other edge does it.
	func testTheMirrorIsForTheLeftHand() throws {
		try hold(0)
		let right = try key("KeyL")
		let twin = try XCTUnwrap(
			model.board.keys.first {
				$0.kind == .character && $0.y == right.y && abs($0.x + $0.width - (model.board.width - right.x)) < $0.width / 2
			})
		XCTAssertNotEqual(twin.code, right.code)
		let does = try XCTUnwrap(layers.deed(right, book.layer))
		try open { $0["layerMirror"] = .flag(true) }
		try hold(0)
		XCTAssertEqual(layers.deed(twin, book.layer), does)
	}

	/// A slide moves the cursor as it always did, and shows no layer however long it lasts.
	func testASlideShowsNoLayer() throws {
		XCTAssertTrue(layers.begin(thumb, try key("Space"), model.settings, 0))
		let (steps, moves) = layers.slide(50, book.layer)
		XCTAssertTrue(moves)
		try perform(steps)
		try perform(layers.pass(900, book.layer))
		XCTAssertEqual(layers.open, .none)
		try letGo(1000)
		XCTAssertEqual(field.before, "")
		// Once the layer served, the thumb that trembles moves nothing.
		field.before = "ab"
		try hold(2000)
		XCTAssertTrue(try land(code("left"), 2600))
		try perform(layers.lift(other, 2620, book.layer))
		XCTAssertFalse(layers.slide(2700, book.layer).moves)
	}

	func testTheSettingSaysWhichLayer() throws {
		try open { $0["layerKey_Space"] = .text("signs") }
		try hold(0)
		XCTAssertEqual(layers.open, .signs)
		XCTAssertFalse(layers.covers(try key("KeyJ"), book.layer))
		try open { $0["layerKey_Space"] = .text("none") }
		XCTAssertFalse(layers.begin(thumb, try key("Space"), model.settings, 0))
	}

	/// A key that writes this text.
	private func text(_ text: String) -> Key { Key(kind: .text, code: nil, text: text, x: 0, y: 0, width: 1) }

	/// A key has the place the layers give it, whatever the keyboard draws there.
	func testThePlaceOfAKey() throws {
		let places: [(KeyKind, String?)] = [(.space, "Space"), (.tab, "Tab"), (.caps, "CapsLock"), (.alt, "AltRight"), (.back, nil), (.text, nil)]
		for (kind, place) in places { XCTAssertEqual(LayerTouch<Int>.place(Key(kind: kind)), place) }
		for (said, place) in [("7", "Digit7"), ("12", nil), ("é", nil)] {
			XCTAssertEqual(LayerTouch<Int>.place(text(said)), place)
		}
		let tab = Key(kind: .tab), back = Key(kind: .back)
		XCTAssertFalse(layers.begin(thumb, back, model.settings, 0))
		XCTAssertFalse(layers.begin(thumb, try key("KeyJ"), model.settings, 0), "a key without a layer")
		XCTAssertNil(layers.deed(tab, book.layer), "no layer is open")
		try hold(0)
		XCTAssertEqual(layers.covers(tab, book.layer), layers.deed(tab, book.layer) != nil)
		XCTAssertTrue(layers.covers(text("7"), book.layer))
		XCTAssertFalse(layers.covers(back, book.layer))
		XCTAssertNil(layers.deed(back, book.layer))
	}

	/// Without a held key nothing happens, and the layer leaves at once when the keyboard goes.
	func testNothingIsHeld() throws {
		XCTAssertFalse(layers.isHeld)
		XCTAssertEqual(layers.pass(0, book.layer), [])
		XCTAssertFalse(layers.slide(0, book.layer).moves)
		XCTAssertFalse(layers.land(other, try key("KeyJ"), 0, book.layer).isTaken)
		XCTAssertEqual(layers.lift(other, 0, book.layer), [])
		XCTAssertEqual(layers.stop(), [])
		try hold(0)
		XCTAssertTrue(layers.isHeld)
		XCTAssertTrue(layers.has(thumb))
		XCTAssertFalse(layers.has(other))
		XCTAssertEqual(layers.stop(), [.shows])
		XCTAssertFalse(layers.isNavigating)
	}

	/// The key of the signs leaves a layer that stays open: it would show nothing of its own under it.
	func testTheKeyOfTheSignsLeavesTheLayer() throws {
		XCTAssertTrue(layers.begin(thumb, try key("Space"), model.settings, 0))
		try letGo(60)
		try hold(200)
		// A letter struck as the second press ends belongs to the layer: it is not written.
		XCTAssertTrue(try land("KeyJ", 790))
		try letGo(800)
		XCTAssertEqual(field.before, " ")
		XCTAssertEqual(layers.land(other, Key(kind: .back), 850, book.layer).steps, [.presses(other)], "Backspace does its own work")
		let page = Key(kind: .page)
		let (steps, isTaken) = layers.land(other, page, 900, book.layer)
		XCTAssertTrue(isTaken)
		XCTAssertEqual(steps, [.shows, .presses(other)])
		XCTAssertEqual(layers.open, .none)
	}

	/// A key with none at the same distance of the other edge keeps its own work.
	func testAKeyWithoutATwin() throws {
		try open { $0["layerMirror"] = .flag(true) }
		layers.follow(model.board, version: model.boardVersion)
		try hold(0)
		let digit = text("7")
		XCTAssertEqual(layers.deed(digit, book.layer), book.layer.deed("Digit7"))
	}

	func testWhatAKeyPlays() {
		XCTAssertEqual(deeds.play(nil), [])
		XCTAssertEqual(deeds.play(.refused("phone", of: nil)), [])
		XCTAssertEqual(deeds.play(.act(KeyboardModel.nothing, repeats: false)), [])
		XCTAssertEqual(deeds.play(.count(3)), [])
		XCTAssertEqual(deeds.play(.act("undo", repeats: false)), ["undo"], "what comes once does so whatever the count")
		XCTAssertEqual(deeds.times, 1)
	}

	/// What selects has a ground and an edge of its own, an action without a sign its name, and an empty key nothing.
	func testTheLooksOfADeed() throws {
		let settings = try Fixtures.settings()
		for isDark in [false, true] {
			let palette = Palette(settings, isDark: isDark, needsStrongEdge: false)
			let selects = DeedLook(palette, .act("selectword", repeats: false), book.signs, book.layer)
			XCTAssertTrue(selects.selects)
			XCTAssertNotEqual(selects.fill, palette.key)
			XCTAssertGreaterThanOrEqual(palette.selection(on: selects.fill).contrast(with: selects.fill), Palette.signContrast)
			XCTAssertEqual(DeedLook(palette, .act("an action to come", repeats: false), book.signs, book.layer).text, "an action to come")
			let empty = DeedLook(palette, nil, book.signs, book.layer)
			XCTAssertNil(empty.sign)
			XCTAssertNil(empty.text)
		}
	}

	/// Every action a key of the layer does, or cannot do on iOS, has a sign that can be drawn or a text, read well.
	func testTheKeysOfTheLayerReadWell() throws {
		let settings = try Fixtures.settings()
		for isDark in [false, true] {
			let palette = Palette(settings, isDark: isDark, needsStrongEdge: false)
			for code in book.layer.codes {
				let deed = try XCTUnwrap(book.layer.deed(code))
				let look = DeedLook(palette, deed, book.signs, book.layer)
				XCTAssertFalse(book.layer.name(deed).isEmpty, code)
				if case .refused(_, nil) = deed { continue }
				XCTAssertTrue(look.sign != nil || look.text != nil, code)
				if case .refused = deed { continue }
				XCTAssertGreaterThanOrEqual(look.ink.contrast(with: look.fill), Palette.textContrast, code)
			}
			XCTAssertGreaterThanOrEqual(palette.opener.ink.contrast(with: palette.opener.fill), Palette.textContrast)
		}
	}

	func testASignIsReadOrRefused() {
		XCTAssertThrowsError(try ActionSigns(json: Data(#"{"selects":[],"icons":[{"id":"undo","path":"X1"}]}"#.utf8)))
		XCTAssertEqual(
			SignPath("M1 2H5V-3.5Z")?.steps, [.move(SIMD2(1, 2)), .line(SIMD2(5, 2)), .line(SIMD2(5, -3.5)), .close])
		XCTAssertEqual(SignPath("O6 7 2")?.steps, [.circle(center: SIMD2(6, 7), radius: 2)])
		for text in ["M1", "X1 2", "L1 2 3"] { XCTAssertNil(SignPath(text), text) }
	}
}
