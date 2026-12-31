// apps/ergoptia/src/ios/tests/screens/app/RowViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// The page of the keys of a row as the user has it: what it lists, and the row it writes in the settings.
@MainActor
final class RowViewTests: AppPageTests {
	private static let row = "row"

	private func open(_ keys: String) throws -> AppModel {
		let model = try begin()
		model.settings[Self.row] = .text(keys)
		present(model, page: RowView(row: try XCTUnwrap(model.catalog.row(Self.row))))
		return model
	}

	func testListsTheKeysByTheirNames() throws {
		_ = try open("even,shift,space:3,text=a=b,enter")
		let names = ["Majuscule", "Espace", "Bouton personnalisé", "Entrée"]
		XCTAssertEqual(screen.names.filter(names.contains), names)
	}

	func testKeysOfOneWidthLoseTheirSliders() throws {
		let model = try open("shift:1.5,space:3")
		XCTAssertEqual(screen.views(UISlider.self).map(\.value), [1.5, 3])
		let toggle = try XCTUnwrap(screen.views(UISwitch.self).first)
		XCTAssertFalse(toggle.isOn)
		toggle.setOn(true, animated: false)
		toggle.sendActions(for: .valueChanged)
		screen.settle()
		XCTAssertEqual(model.settings.text(Self.row), "even,shift:1.5,space:3", "each width is kept for later")
		XCTAssertEqual(screen.views(UISlider.self).count, 0)
	}

	func testWidensAKey() throws {
		let model = try open("shift,space:3")
		let slider = try XCTUnwrap(screen.views(UISlider.self).first)
		XCTAssertEqual(slider.minimumValue, Float(RowKeys.widths.lowerBound), accuracy: 0.001)
		slider.value = 2
		slider.sendActions(for: .valueChanged)
		screen.settle()
		XCTAssertEqual(model.settings.text(Self.row), "shift:2,space:3")
	}

	func testWritesTheTextOfAKeyOfTheUsersOwn() throws {
		let model = try open("even,text=a=,enter")
		try write("bonjour", in: "Ce qu’elle écrit")
		try write("bj", in: "Ce qui est dessiné, si c’est autre chose")
		XCTAssertEqual(RowKeys(model.settings.text(Self.row)).items.map(\.text), ["bonjour", ""])
		XCTAssertEqual(RowKeys(model.settings.text(Self.row)).items.map(\.label), ["bj", ""])
	}

	func testPutsTheFirstRowBack() throws {
		let model = try open("shift,enter")
		try screen.tap("Remettre la rangée d’origine")
		XCTAssertFalse(model.settings.isChosen(Self.row))
		XCTAssertFalse(screen.has("Remettre la rangée d’origine"), "there is nothing left to put back")
		XCTAssertTrue(screen.has("Touche magique ★"))
	}
}
