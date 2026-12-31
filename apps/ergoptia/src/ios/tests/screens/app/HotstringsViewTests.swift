// apps/ergoptia/src/ios/tests/screens/app/HotstringsViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// The page of the hotstrings as the user has it.
@MainActor
final class HotstringsViewTests: AppPageTests {
	private static let trigger = "Abréviation, par exemple adr"

	private func open(_ own: [Settings.Own] = []) throws -> AppModel {
		let model = try begin()
		model.settings.hotstrings = own
		present(model, page: HotstringsView())
		return model
	}

	func testAFamilyIsTurnedOff() throws {
		let model = try open()
		let family = model.families[0]
		XCTAssertTrue(model.settings.isOn(family))
		XCTAssertTrue(screen.names.contains { $0.contains(family.name) && $0.contains(family.hint) }, "\(screen.names)")
		let toggle = try XCTUnwrap(screen.views(UISwitch.self).first)
		XCTAssertTrue(toggle.isOn)
		toggle.setOn(false, animated: false)
		toggle.sendActions(for: .valueChanged)
		screen.settle()
		XCTAssertFalse(model.settings.isOn(family))
	}

	func testListsThoseOfTheUser() throws {
		_ = try open([.init(trigger: "adr", output: "12 rue des Lilas")])
		XCTAssertTrue(screen.all.contains { ($0.name + $0.value).contains("adr") && ($0.name + $0.value).contains("12 rue des Lilas") }, "\(screen.names)")
	}

	func testAnAbbreviationWithoutTextIsNotAdded() throws {
		let model = try open()
		XCTAssertTrue(try screen.find("Ajouter").isOff)
		try write("adr", in: Self.trigger)
		XCTAssertTrue(try screen.find("Ajouter").isOff, "it has no text yet")
		XCTAssertEqual(model.settings.hotstrings, [])
	}

	func testTheSearchFindsTheActiveOnesByTheirTextToo() throws {
		_ = try open([.init(trigger: "adr", output: "12 rue des Lilas")])
		try write("rue des lilas", in: Texts.Hotstrings.find)
		XCTAssertTrue(screen.all.contains { ($0.name + $0.value).contains("adr") && ($0.name + $0.value).contains("12 rue des Lilas") }, "\(screen.names)")
		XCTAssertFalse(screen.has("Ajouter"), "what is found takes the place of the choices")
		try write("xyzxyz", in: Texts.Hotstrings.find)
		XCTAssertTrue(screen.has(Texts.Hotstrings.none))
		try write("", in: Texts.Hotstrings.find)
		XCTAssertTrue(screen.has("Ajouter"))
	}

	func testTheSearchSaysHowManyItLeavesOut() throws {
		let most = Hotstrings.mostFound
		_ = try open((0..<most + 2).map { .init(trigger: "zq\($0)", output: "zqzq") })
		try write("zqzq", in: Texts.Hotstrings.find)
		try screen.bring(Texts.Hotstrings.others.with("count", 2))
	}
}
