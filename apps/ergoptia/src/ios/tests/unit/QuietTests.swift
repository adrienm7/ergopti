// apps/ergoptia/src/ios/tests/unit/QuietTests.swift

import XCTest

@testable import KeyboardCore

/// « Laisser mon texte tranquille »: one tap, and what is typed is what is written. The cases of QuietTest.java.
final class QuietTests: XCTestCase {
	private let field = Field()

	private func model(_ change: (inout Settings) -> Void = { _ in }) throws -> KeyboardModel {
		let model = try Fixtures.model(field, Fixtures.words(), change)
		model.start(.text)
		return model
	}

	private func write(_ text: String, _ model: KeyboardModel) { for scalar in text.unicodeScalars { model.typist.type(String(scalar)) } }

	func testNothingIsChangedUntilItIsTappedAgain() throws {
		let model = try model()
		_ = model.press(Key(kind: .quiet), time: 0)
		XCTAssertTrue(model.isQuiet)
		XCTAssertEqual(model.shift, .off)
		let text = "regle  maisno. etat; j'ai manger "
		write(text, model)
		XCTAssertEqual(field.before, text)
		field.before = ""
		write("maisno", model)
		XCTAssertTrue(model.typist.tips().contains { $0.label == "maison" && $0.kind == .word }, "a tap may still correct")
		// What is asked for is still done.
		field.before = ""
		write("bjr★", model)
		XCTAssertEqual(field.before, "bonjour")
		_ = model.press(Key(kind: .quiet), time: 1)
		field.before = ""
		write("maisno ", model)
		XCTAssertEqual(field.before, "maison ")
	}

	/// Who asked for no correction at all is offered none here either, and a line keeps its last word.
	func testWhatWasAlreadyOffStaysOff() throws {
		let model = try model { $0["correct"] = .text("off") }
		write("maisno", model)
		let usual = model.typist.tips()
		model.leaveAlone(true)
		XCTAssertEqual(model.typist.tips(), usual)
		field.before = ""
		write("etait", model)
		model.typist.enter()
		XCTAssertEqual(field.before, "etait\n")
	}

	func testOnlyWhereItSaysSomething() throws {
		let model = try model()
		XCTAssertTrue(model.takesQuiet)
		for field in [FieldKind.address, .mail, .search, .numbers(sign: nil)] {
			model.start(field)
			XCTAssertFalse(model.takesQuiet)
		}
		var manners = FieldManners()
		manners.isCode = true
		model.start(.text, manners)
		XCTAssertFalse(model.takesQuiet, "a code is left alone already")
	}

	/// The buttons the user chose come before it when they need its room; once on it stays, to be turned off.
	func testTheChosenButtonsComeFirst() throws {
		var settings = try Fixtures.settings()
		let bar = BarChoices(settings)
		XCTAssertTrue(bar.showsQuiet(isOn: false, beside: 5, isOffered: false, in: 330))
		XCTAssertFalse(bar.showsQuiet(isOn: false, beside: 7, isOffered: false, in: 330))
		XCTAssertTrue(bar.showsQuiet(isOn: true, beside: 7, isOffered: false, in: 330))
		XCTAssertTrue(bar.showsQuiet(isOn: false, beside: 1, isOffered: true, in: 330))
		XCTAssertFalse(bar.showsQuiet(isOn: false, beside: 1, isOffered: true, in: 260), "three offers come first")
		settings["quiet"] = .flag(false)
		XCTAssertFalse(BarChoices(settings).showsQuiet(isOn: true, beside: 0, isOffered: false, in: 330))
	}
}
