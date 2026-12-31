// apps/ergoptia/src/ios/tests/unit/CasesTests.swift

import XCTest

@testable import KeyboardCore

/// Shift on a word around the cursor, or on what is selected, changes its case: the cases of CasesTest.java.
final class CasesTests: XCTestCase {
	private let field = Field()

	private func typist() throws -> Typist {
		Typist(
			layout: try Fixtures.layout("ergopti"), hotstrings: try Fixtures.hotstrings(Fixtures.usualFamilies()),
			spaces: try Fixtures.spaces(), rules: try Fixtures.rules(), words: try Fixtures.words(), target: field)
	}

	func testTheWordAroundTheCursorGoesThroughTheCases() throws {
		let typist = try typist()
		(field.before, field.after) = ("un é", "té chaud")
		for word in ["É|té", "É|TÉ", "é|té"] {
			XCTAssertTrue(typist.recase(isHeld: true))
			XCTAssertEqual("\(field.before)|\(field.after)", "un \(word) chaud", "the cursor stays in its word")
		}
	}

	/// « ß » has two capitals: the cursor stays between the same letters.
	func testTheCursorFollowsAWordThatGetsLonger() throws {
		let typist = try typist()
		(field.before, field.after) = ("eine Straß", "e hier")
		for word in ["STRASS|E", "strass|e"] {
			XCTAssertTrue(typist.recase(isHeld: true))
			XCTAssertEqual("\(field.before)|\(field.after)", "eine \(word) hier")
		}
		(field.before, field.after) = ("ΟΔ", "ΟΣ")
		XCTAssertTrue(typist.recase(isHeld: true))
		XCTAssertEqual("\(field.before)|\(field.after)", "οδ|ος", "the sigma that ends a word")
	}

	func testASelectionGoesThroughTheCases() throws {
		let typist = try typist()
		(field.before, field.selected, field.after) = ("dire à ", "jean-pierre d’abord", ", puis")
		for text in ["Jean-Pierre D’abord", "JEAN-PIERRE D’ABORD", "jean-pierre d’abord"] {
			XCTAssertTrue(typist.recase(isHeld: false))
			XCTAssertEqual(field.before + field.after, "dire à \(text), puis")
		}
		(field.before, field.after) = ("dire à je", "an-pierre d’abord, puis")
		XCTAssertTrue(typist.recase(isHeld: true))
		XCTAssertEqual(field.before + field.after, "dire à Jean-pierre d’abord, puis", "the cursor went into another word")
	}

	/// A tap in a word is for the next key; held at its end, Shift changes the word just written.
	func testATapInAWordIsForTheNextKey() throws {
		let typist = try typist()
		for (before, after) in [("", "un mot"), ("un", " mot"), ("un m", "ot"), ("un mot", "")] {
			(field.before, field.after) = (before, after)
			XCTAssertFalse(typist.recase(isHeld: false), "\(before)|\(after)")
		}
		XCTAssertTrue(typist.recase(isHeld: true))
		XCTAssertEqual(field.before, "un Mot")
		field.before = "un "
		XCTAssertFalse(typist.recase(isHeld: true), "no word stands there")
	}

	func testItIsLeftAloneWhereItMayNot() throws {
		let typist = try typist()
		(field.before, field.after) = ("un m", "ot")
		typist.options.recases = false
		XCTAssertFalse(typist.recase(isHeld: true))
		(typist.options.recases, typist.options.takesWords) = (true, false)
		XCTAssertFalse(typist.recase(isHeld: true))
		typist.options.takesWords = true
		field.selected = "12 34"
		XCTAssertFalse(typist.recase(isHeld: true), "nothing there has a case")
	}

	func testAWordWithBothCasesBecomesSmall() {
		XCTAssertEqual(["iPhone", "a", "A"].map(Casing.next), ["iphone", "A", "a"])
	}
}
