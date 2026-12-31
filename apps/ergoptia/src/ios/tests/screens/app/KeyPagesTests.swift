// apps/ergoptia/src/ios/tests/screens/app/KeyPagesTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// The pages that change a key of the layout and what its long press offers, as the user has them.
@MainActor
final class KeyPagesTests: AppPageTests {
	private static let layout = "ergopti"
	private static let key = "KeyA"

	private func open(_ page: some View, layout: String = layout, _ change: (inout Settings) -> Void = { _ in }) throws -> AppModel {
		let model = try begin()
		model.settings.layout = layout
		change(&model.settings)
		present(model, page: page)
		return model
	}

	// ======= Keys =======

	func testChangesAKey() throws {
		let model = try open(KeysView(layout: Self.layout))
		try enter("change-\(Self.key)")
		let fields = screen.views(UITextField.self)
		XCTAssertEqual(fields.first?.text, "a", "it shows what the key writes now")
		XCTAssertEqual(fields.first?.accessibilityLabel, "Seule")
		try write("à", in: "level-0")
		try enter("key-save")
		let changed = try XCTUnwrap(model.settings.ownKeys(Self.layout)[Self.key])
		XCTAssertEqual(changed[0], "à")
		XCTAssertEqual(changed[1], "A", "the other levels stay")
		XCTAssertFalse(screen.has("key-save"), "the page of the key is left")
	}

	func testALevelLeftEmptyWritesNothing() throws {
		let model = try open(KeysView(layout: Self.layout))
		try enter("change-\(Self.key)")
		try write("", in: "level-1")
		try enter("key-save")
		XCTAssertEqual(try XCTUnwrap(model.settings.ownKeys(Self.layout)[Self.key])[1], nil)
	}

	func testGivesAKeyBackWhatTheLayoutHasForIt() throws {
		let model = try open(KeysView(layout: Self.layout)) { $0.change(Self.key, of: Self.layout, to: ["à", "À", nil, nil]) }
		try enter("change-\(Self.key)")
		try enter(Texts.Keys.resetOne)
		XCTAssertEqual(model.settings.ownKeys(Self.layout).count, 0)
		XCTAssertFalse(screen.has(Texts.Keys.resetOne), "the page of the key is left")
	}

	func testGivesAllTheKeysBack() throws {
		let model = try open(KeysView(layout: Self.layout)) { $0.change(Self.key, of: Self.layout, to: ["à", "À", nil, nil]) }
		try enter(Texts.Keys.reset)
		XCTAssertEqual(model.settings.ownKeys(Self.layout).count, 0)
		XCTAssertFalse(screen.has(Texts.Keys.reset), "there is nothing left to put back")
	}

	func testSaysHowABoardOfSignalsIsWritten() throws {
		let board = try XCTUnwrap(Store.files.layout("board-morse-one", try begin().settings).big)
		let first = try XCTUnwrap(board.guide.first)
		_ = try open(KeysView(layout: "board-morse-one"), layout: "board-morse-one")
		XCTAssertTrue(screen.all.contains { ($0.name + $0.value).contains(first.text) && ($0.name + $0.value).contains(first.how) }, "\(screen.names)")
		XCTAssertFalse(screen.has("change-\(Self.key)"), "there is no key to change")
	}

	func testSaysThatABoardWithItsLettersDoesNotChange() throws {
		_ = try open(KeysView(layout: "board-thumb"), layout: "board-thumb")
		XCTAssertTrue(screen.has("Les grandes touches de ce clavier montrent toutes leurs lettres et ne se changent pas."), "\(screen.names)")
	}

	// ======= Long presses =======

	func testChoosesTheSignsOfALongPress() throws {
		let model = try open(HeldView())
		try enter("held-\(Self.key)")
		let written = screen.views(UITextField.self).compactMap(\.text)
		XCTAssertFalse(try XCTUnwrap(written.first).isEmpty, "it shows the signs of now")
		try write("à â à", in: "held-signs")
		try enter("held-save")
		XCTAssertEqual(model.settings.held(Self.layout), [Self.key: "à â"], "a sign asked twice is offered once")
		XCTAssertFalse(screen.has("held-save"))
	}

	func testGivesAllTheLongPressesBack() throws {
		let model = try open(HeldView()) { $0.hold(Self.key, of: Self.layout, "à") }
		try enter(Texts.Keys.reset)
		XCTAssertEqual(model.settings.held(Self.layout), [:])
		XCTAssertFalse(screen.has(Texts.Keys.reset), "there is nothing left to put back")
	}

	func testGivesALongPressItsFirstSignsBack() throws {
		let model = try open(HeldView()) { $0.hold(Self.key, of: Self.layout, "à") }
		XCTAssertTrue(try screen.find("held-\(Self.key)").name.contains("Choisi"), "VoiceOver says which ones were changed")
		try enter("held-\(Self.key)")
		try enter("D’origine")
		XCTAssertEqual(model.settings.held(Self.layout), [:])
		XCTAssertFalse(screen.has("held-save"))
	}
}
