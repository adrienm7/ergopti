// apps/ergoptia/src/ios/tests/screens/app/ReplaceViewTests.swift

import KeyboardCore
import SwiftUI
import XCTest

@testable import KeyboardSettings

/// What takes the place of all the settings at once: the user first sees what changes, and nothing is lost.
@MainActor
final class ReplaceViewTests: AppPageTests {
	private static let own = "own-la-mienne"

	private func ask(_ model: AppModel) throws {
		present(model, page: ReplaceView(replacement: try XCTUnwrap(model.replacement)))
	}

	private func layoutFile(_ name: String) throws -> Data {
		let keys = Dictionary(uniqueKeysWithValues: "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { ("Key\($0)", [$0.lowercased()]) })
		return try JSONSerialization.data(withJSONObject: ["name": name, "rows": keys, "dead": [String: String]()] as [String: Any])
	}

	func testPutsEverythingBackThenUndoesIt() throws {
		let model = try begin()
		model.settings["hold"] = .number(500)
		model.askReset()
		XCTAssertEqual(model.settings.number("hold"), 500, "it asks first")
		try ask(model)
		XCTAssertTrue(screen.has(Texts.Backup.reset))
		try screen.bring("Durée de l’appui long : 500 ms → 320 ms")
		try screen.tap("replace")
		XCTAssertFalse(model.settings.isChosen("hold"))
		XCTAssertEqual(model.notice, Texts.Backup.resetDone)
		model.goBack()
		XCTAssertEqual(model.settings.number("hold"), 500)
		XCTAssertEqual(model.notice, Texts.Backup.backDone)
	}

	func testSaysThatNothingWouldChange() throws {
		let model = try begin()
		model.askReset()
		try ask(model)
		try screen.bring(Texts.Backup.same)
	}

	func testReadsAFileWithALayoutOfTheUser() throws {
		let model = try begin()
		model.add(layout: try layoutFile("La mienne"))
		XCTAssertNil(model.problem)
		XCTAssertEqual(model.settings.layout, Self.own, "a layout brought is used at once")
		XCTAssertEqual(model.layoutName, "La mienne")
		let file = try model.backup()
		model.remove(layout: Self.own)
		XCTAssertFalse(model.layouts.contains { $0.id == Self.own })
		XCTAssertEqual(model.settings.layout, Settings.usualLayout, "the keyboard never stays without a layout")

		model.ask(file)
		try ask(model)
		XCTAssertTrue(screen.has(Texts.Backup.readTitle))
		XCTAssertFalse(model.layouts.contains { $0.id == Self.own }, "nothing is written before the user agrees")
		try screen.tap("replace")
		XCTAssertEqual(model.layoutName, "La mienne")
		model.remove(layout: Self.own)
	}

	func testSaysHowManySettingsHaveNoUseHere() throws {
		let model = try begin()
		model.ask(Data(#"{"format": 1, "booleans": {"nothingHere": true}, "numbers": {"nothingThere": 3}, "texts": {}, "layouts": {}}"#.utf8))
		try ask(model)
		try screen.bring("\(Texts.Backup.unknown.with("count", 2)) sur iOS : la prochaine sauvegarde les garde.")
	}

	func testRefusesWhatIsNoBackupAndWhatIsNoLayout() throws {
		let model = try begin()
		model.ask(Data("{}".utf8))
		XCTAssertNil(model.replacement)
		XCTAssertEqual(model.problem, "Sauvegarde non lue : ce fichier n’est pas une sauvegarde du clavier")
		model.problem = nil
		let (layouts, used) = (model.layouts.map(\.id), model.settings.layout)
		model.add(layout: Data("nothing".utf8))
		XCTAssertTrue(try XCTUnwrap(model.problem).hasPrefix("Fichier refusé : "))
		XCTAssertEqual(model.layouts.map(\.id), layouts)
		XCTAssertEqual(model.settings.layout, used)
	}
}
