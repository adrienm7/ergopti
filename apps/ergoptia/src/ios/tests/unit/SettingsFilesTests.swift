// apps/ergoptia/src/ios/tests/unit/SettingsFilesTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// Which of the two files of the settings is believed, when the app starts.
final class SettingsFilesTests: XCTestCase {
	private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
	private var truth: URL { folder.appendingPathComponent("config.toml") }
	private var copy: URL { folder.appendingPathComponent("settings.json") }

	override func setUpWithError() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func files() throws -> SettingsFiles {
		SettingsFiles(truth: truth, copy: copy, families: try Fixtures.families()) { [truth] in
			UserFile.read(truth, failed: { _, _ in }, UserFile.text)
		}
	}

	/// What the copy holds, as the keyboard reads it.
	private func copied() throws -> Settings {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		return try Settings(catalog, json: UserFile.read(copy, failed: { _, _ in }) { $0 })
	}

	/// The app stops and starts again.
	private func start() throws -> Settings { try files().opened(copied()).settings }

	private func text() throws -> String { try String(contentsOf: truth, encoding: .utf8) }

	func testNothingIsWrittenBeforeAChange() throws {
		_ = try start()
		XCTAssertFalse(FileManager.default.fileExists(atPath: truth.path))
	}

	/// The settings a version before left, which wrote no config.toml: they go there once, and a choice made since stays.
	func testTheSettingsOfTheVersionsBeforeGoToTheFileOnce() throws {
		try Data(#"{"values":{"round":12,"theme":"blue"},"families":{"rolls":true},"layout":"bepo","hotstrings":[{"trigger":"a","output":"b"}],"turns":{"layout":2}}"#.utf8)
			.write(to: copy)
		var settings = try start()
		XCTAssertEqual(settings.number("round"), 12)
		XCTAssertEqual(settings.layout, "bepo")
		XCTAssertEqual(settings.hotstrings.count, 1)
		for line in ["round = 12", "theme = \"blue\"", "rolls = true", "layout = \"bepo\""] { XCTAssertTrue(try text().contains(line), line) }
		settings["round"] = .number(3)
		try files().save(settings)
		XCTAssertEqual(try start().number("round"), 3)
	}

	/// A version before was put back for a while, and changed a setting: it knows nothing of the file, whose values are older.
	func testAVersionBeforePutBackIsBelieved() throws {
		var settings = try copied()
		settings["round"] = .number(12)
		try files().save(settings)
		settings["round"] = .number(3)
		settings.config = nil
		try settings.encoded().write(to: copy)
		XCTAssertEqual(try start().number("round"), 3)
		XCTAssertTrue(try text().contains("round = 3"))
	}

	/// The file is the truth, and what no file holds stays.
	func testAnotherFileIsRead() throws {
		var settings = try copied()
		settings["round"] = .number(12)
		settings.hotstrings = [.init(trigger: "a", output: "b")]
		try files().save(settings)
		let mine = "# mine\n[phone]\nspace = 9\nbad\n"
		try Data(mine.utf8).write(to: truth)
		let (now, broken) = try files().opened(copied())
		XCTAssertEqual(now.number("space"), 9)
		XCTAssertFalse(now.isChosen("round"))
		XCTAssertEqual(now.hotstrings.count, 1)
		XCTAssertEqual(broken, [4])
		XCTAssertEqual(try text(), mine)
		XCTAssertEqual(try copied().number("space"), 9, "the keyboard reads the copy")
	}

	/// The copy is lost or damaged: the file gives everything back but what only the copy held.
	func testTheFileOutlivesItsCopy() throws {
		var settings = try copied()
		settings["round"] = .number(12)
		try files().save(settings)
		try FileManager.default.removeItem(at: copy)
		XCTAssertEqual(try start().number("round"), 12)
	}

	/// Bytes that are no text: they are set aside, and the copy writes the file again.
	func testADamagedFileIsWrittenAgain() throws {
		var settings = try copied()
		settings["round"] = .number(12)
		try files().save(settings)
		try Data([0xFF, 0xFE, 0]).write(to: truth)
		XCTAssertEqual(try start().number("round"), 12)
		XCTAssertTrue(try text().contains("round = 12"))
		XCTAssertEqual(UserFile.aside(truth).count, 1)
	}

	/// A file that did not change is not written again: its date says so.
	func testTheSameSettingsLeaveTheFileAlone() throws {
		var settings = try copied()
		settings["round"] = .number(12)
		try files().save(settings)
		let old = Date(timeIntervalSince1970: 1_000_000)
		try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: truth.path)
		try files().save(settings)
		XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: truth.path)[.modificationDate] as? Date, old)
	}
}
