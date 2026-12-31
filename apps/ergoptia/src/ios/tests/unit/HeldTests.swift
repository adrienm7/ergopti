// apps/ergoptia/src/ios/tests/unit/HeldTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The signs of a long press, as HeldTest and HeldUsesTest of Android hold them.
final class HeldTests: XCTestCase {
	private func model(_ change: @escaping (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		try Fixtures.model(Field(), Fixtures.words()) {
			$0["caps"] = .flag(false)
			change(&$0)
		}
	}

	private func key(_ letter: String, _ model: KeyboardModel) throws -> Key {
		try XCTUnwrap(model.board.keys.first { model.drawn($0) == letter }, letter)
	}

	func testALetterOffersItsAccents() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words()) { $0["caps"] = .flag(false) }
		let key = try key("e", model)
		let signs = model.signs(over: key)
		XCTAssertEqual(signs.first, "e")
		XCTAssertEqual(signs.filter { "éèêë".contains($0) }.count, 4, "\(signs)")
		XCTAssertEqual(signs[1], "E", "a finger that does not move writes the capital, as on Android")
		XCTAssertEqual(Set(signs).count, signs.count)
		model.pick("ê", time: 0)
		XCTAssertEqual(field.before, "ê")
	}

	func testTheUserChoosesTheSignsOfAKey() throws {
		let plain = try model()
		let key = try key("n", plain)
		let (id, code) = (plain.typist.layout.id, try XCTUnwrap(key.code))
		func signs(_ own: String?) throws -> [String] { try model { $0.hold(code, of: id, own) }.signs(over: key) }
		XCTAssertEqual(try signs("  ñ  .com ñ № "), ["n", "ñ", ".com", "№"])
		XCTAssertEqual(
			Held.signs(plain.typist.layout, code: code, now: "N", own: "ñ .com №", accents: plain.settings.letterAccents), ["N", "Ñ", ".com", "№"])
		XCTAssertEqual(try signs(""), ["n"], "nothing but the letter: a long press writes it")
		XCTAssertEqual(try signs(nil), plain.signs(over: key))
		var settings = plain.settings
		settings.hold(code, of: id, "ñ")
		XCTAssertEqual(settings.held(id), [code: "ñ"])
		settings.hold(code, of: id, nil)
		XCTAssertTrue(settings.held(id).isEmpty)
		XCTAssertEqual(Held.parted("a b c d e f g h i j").count, Held.most)
	}

	/// Off, the places never move; on, what is picked comes first.
	func testTheUsualSignsComeFirstWhenAsked() throws {
		let plain = try model()
		let key = try key("o", plain)
		let signs = plain.signs(over: key)
		plain.pick(signs[2], time: 0)
		XCTAssertEqual(plain.heldUses, HeldUses(), "off: nothing is counted")
		let used = try model { $0["heldByUse"] = .flag(true) }
		used.pick(signs[2], time: 0)
		XCTAssertEqual(used.signs(over: key)[1], signs[2])
		let quiet = try model {
			$0["heldByUse"] = .flag(true)
			$0["learn"] = .flag(false)
		}
		quiet.pick(signs[1], time: 0)
		XCTAssertEqual(quiet.heldUses, HeldUses(), "nothing is counted by who wants nothing learned")
	}

	func testWhatWasUsualGivesWay() {
		let signs = ["e", "é", "è", "ê"]
		var uses = HeldUses()
		uses.use("ê")
		uses.use("ê")
		uses.use("è")
		XCTAssertEqual(uses.sorted(signs), ["e", "ê", "è", "é"])
		XCTAssertEqual(uses.sorted(["E", "É", "È", "Ê"]), ["E", "Ê", "È", "É"], "a capital follows its letter")
		for _ in 0..<70 { uses.use("é") }
		XCTAssertEqual(uses.sorted(signs), ["e", "é", "ê", "è"])
		XCTAssertEqual(uses.sorted(["e"]), ["e"])
	}

	func testTheListHoldsTheKeysThatOfferSigns() throws {
		let layout = try Fixtures.model(Field(), Fixtures.words()).typist.layout
		let codes = Held.codes(layout)
		XCTAssertFalse(codes.contains("Space"))
		for code in codes { XCTAssertNil(Layout.deadKey(layout.value(code, []))) }
		XCTAssertEqual(codes.first.flatMap { layout.value($0, []) }, "a")
		XCTAssertEqual(Held.written(["é", "\u{1}acute", " ", "a"]), "é a")
	}
}
