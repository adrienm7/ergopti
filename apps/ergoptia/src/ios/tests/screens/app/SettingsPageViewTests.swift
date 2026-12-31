// apps/ergoptia/src/ios/tests/screens/app/SettingsPageViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// A page of settings as the user has it, whatever its description lists.
@MainActor
final class SettingsPageViewTests: AppPageTests {
	/// How long the page takes to go to the line it was opened for, in seconds.
	private static let scrolled = 1.0

	/// The page of a row with that row alone, so that nothing is scrolled away.
	private func open(_ id: String, target: String? = nil, whole: Bool = false) throws -> AppModel {
		let model = try begin()
		let page = try XCTUnwrap(model.catalog.pages.first { $0.rows.contains { $0.id == id } })
		present(model, page: SettingsPageView(page: whole ? page : try Self.alone(id), target: target))
		return model
	}

	/// The description the app carries, with one row of one page.
	private static func alone(_ id: String) throws -> SettingsCatalog.Page {
		let file = Store.resources.appendingPathComponent("settings.json")
		var all = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
		let pages = try XCTUnwrap(all["pages"] as? [[String: Any]])
		all["pages"] = pages.compactMap { page -> [String: Any]? in
			let rows = (page["rows"] as? [[String: Any]] ?? []).filter { $0["id"] as? String == id }
			return rows.isEmpty ? nil : page.merging(["rows": rows]) { $1 }
		}
		return try XCTUnwrap(try SettingsCatalog(json: JSONSerialization.data(withJSONObject: all)).pages.first)
	}

	func testASwitchChangesItsSetting() throws {
		let model = try open("caps")
		let toggle = try XCTUnwrap(screen.views(UISwitch.self).first)
		XCTAssertTrue(toggle.isOn)
		toggle.setOn(false, animated: false)
		toggle.sendActions(for: .valueChanged)
		screen.settle()
		XCTAssertFalse(model.settings.flag("caps"))
	}

	func testASliderSaysItsValueWithItsUnit() throws {
		let model = try open("hold")
		XCTAssertTrue(screen.all.contains { ($0.name + $0.value).contains("320 ms") }, "\(screen.names)")
		let slider = try XCTUnwrap(screen.views(UISlider.self).first)
		XCTAssertEqual([slider.minimumValue, slider.maximumValue], [150, 800])
		slider.value = 500
		slider.sendActions(for: .valueChanged)
		screen.settle()
		XCTAssertEqual(model.settings.number("hold"), 500)
		XCTAssertTrue(screen.all.contains { ($0.name + $0.value).contains("500 ms") }, "\(screen.names)")
	}

	/// A menu would cut these names: they have a page, and the row says the whole name of the one in force.
	func testLongNamesHaveTheirPage() throws {
		let model = try open("zero")
		let row = try XCTUnwrap(model.catalog.row("zero"))
		let names = try XCTUnwrap(row.names)
		let line = try XCTUnwrap(screen.names.first { $0.contains(row.label) && $0.contains(names[1]) }, "\(screen.names)")
		try enter(line)
		let choices = screen.all.filter { names.contains($0.name) }
		XCTAssertEqual(choices.map(\.name), names)
		XCTAssertEqual(choices.filter(\.isChosen).map(\.name), [names[1]])
		try screen.tap(names[0])
		XCTAssertEqual(model.settings.text(Settings.name(row, model.mode)), "")
		XCTAssertEqual(screen.all.filter { names.contains($0.name) && $0.isChosen }.map(\.name), [names[0]])
	}

	func testAnActionPutsTheSizesBack() throws {
		let model = try open("slot:resetSize")
		let height = Settings.name(try XCTUnwrap(model.catalog.row("height")), model.mode)
		model.settings[height] = .number(model.settings.number(height) + 1)
		XCTAssertTrue(model.settings.isChosen(height))
		try screen.tap("slot:resetSize")
		XCTAssertFalse(model.settings.isChosen(height))
	}

	/// The rows most people never change wait behind a button, unless the search leads to one of them.
	func testKeepsTheRareRowsBack() throws {
		_ = try open("tool8", whole: true)
		XCTAssertFalse(screen.has("Bouton de la disposition"))
		_ = try open("tool8", target: "barName", whole: true)
		screen.settle(Self.scrolled)
		XCTAssertTrue(screen.names.contains { $0.contains("Bouton de la disposition") }, "\(screen.names)")
	}

	/// What is forgotten for good is asked first: a tap alone forgets nothing.
	func testAsksBeforeItForgets() throws {
		let model = try open("slot:forgetCopies")
		let before = model.settings.forgottenCopies
		try screen.tap("Oublier les copies sensibles")
		XCTAssertEqual(model.settings.forgottenCopies, before)
	}
}
