// apps/ergoptia/src/ios/tests/unit/PauseTests.swift

import XCTest

@testable import KeyboardCore

/// While the pause lasts, nothing typed is learned; what the keyboard knew stays offered.
final class PauseTests: XCTestCase {
	private let field = Field()

	/// What the keyboard holds once a new word and an address were typed.
	private func typed(isPaused: Bool) throws -> (words: String, addresses: [String], held: HeldUses) {
		let words = try Fixtures.words(learned: "")
		let before = words.learned
		field.before = ""
		let model = try Fixtures.model(field, words) {
			$0["paused"] = .flag(isPaused)
			$0["heldByUse"] = .flag(true)
		}
		model.typist.addresses = try Addresses([], rules: Addresses.Rules(most: 5, shortest: 1, domains: ["exemple.fr"]))
		model.start(.text)
		for sign in "la glorbiture la glorbiture paul@exemple.fr " { model.typist.type(String(sign)) }
		model.pick("œ")
		return (words.learned == before ? "" : words.learned, model.typist.addresses!.all, model.heldUses)
	}

	func testNothingIsLearnedWhileItLasts() throws {
		let usual = try typed(isPaused: false)
		XCTAssertTrue(usual.words.contains("glorbiture"), usual.words)
		XCTAssertEqual(usual.addresses, ["paul@exemple.fr"])
		XCTAssertNotEqual(usual.held, HeldUses())
		let paused = try typed(isPaused: true)
		XCTAssertEqual(paused.words, "")
		XCTAssertEqual(paused.addresses, [])
		XCTAssertEqual(paused.held, HeldUses())
	}

	func testWhatWasKnownStaysOffered() throws {
		let words = try Fixtures.words(learned: typed(isPaused: false).words)
		field.before = ""
		let model = try Fixtures.model(field, words) { $0["paused"] = .flag(true) }
		model.start(.text)
		for sign in "la glorb" { model.typist.type(String(sign)) }
		XCTAssertTrue(model.tips().contains { $0.label == "glorbiture" }, "\(model.tips().map(\.label))")
	}
}
