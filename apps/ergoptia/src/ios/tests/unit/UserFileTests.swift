// apps/ergoptia/src/ios/tests/unit/UserFileTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The files of the user, damaged: the keyboard goes on, and nothing of theirs is erased in silence.
final class UserFileTests: XCTestCase {
	private var folder: URL!
	private var file: URL { folder.appendingPathComponent("learned.tsv") }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func write(_ text: String) throws { try Data(text.utf8).write(to: file) }

	func testDamagedWordsAreSetAsideAndTheKeyboardLearnsAgain() throws {
		let words = try Fixtures.words()
		try words.remember("9\t1\tzorblax\nbanned\tquux\n")
		let good = words.learned
		XCTAssertTrue(good.contains("zorblax") && good.contains("quux"))
		for (count, damaged) in ["\0\0\0", "9\t1\tautre\n9\t", "9\t1\tautre\nbanned\tmot\nx\t1\tmot\n", "9\t1\tautre\nday\tx\tautre\n"].enumerated() {
			try write(damaged)
			var places: [URL?] = []
			XCTAssertNil(UserFile.read(file, failed: { places.append($1) }) { try words.remember(UserFile.text($0)) })
			XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
			let place = try XCTUnwrap(places.first ?? nil)
			XCTAssertEqual(try String(contentsOf: place, encoding: .utf8), damaged, "kept whole")
			XCTAssertEqual(UserFile.aside(file).count, count + 1, "beside those before it")
			XCTAssertFalse(words.learned.contains("autre"), "never half read")
			// What is learned from now on is kept, and read again.
			try write(good)
			XCTAssertNotNil(UserFile.read(file, failed: { XCTFail("\($0) \(String(describing: $1))") }) { try words.remember(UserFile.text($0)) })
			XCTAssertEqual(words.learned, good)
		}
	}

	/// A folder that lets nothing move keeps the damaged file where it is; one that is gone holds none.
	func testWhatCannotMoveStays() throws {
		XCTAssertThrowsError(try UserFile.text(Data([0xFF, 0xFE, 0xFD])))
		XCTAssertEqual(try UserFile.text(Data("é".utf8)), "é")
		XCTAssertEqual(UserFile.aside(folder.appendingPathComponent("none/learned.tsv")), [])
		try write("{")
		var said: [URL?] = []
		XCTAssertNil(
			UserFile.read(file, failed: { said.append($1) }) { _ in
				// Something else took it away while it was read: there is nothing left to move.
				try FileManager.default.removeItem(at: self.file)
				throw KeyboardDataError("damaged")
			} as Data?)
		XCTAssertEqual(said, [nil])
		XCTAssertEqual(UserFile.aside(file), [])
	}

	/// Settings, choices, addresses and touches cut short give the usual ones.
	func testEveryOtherFileGivesTheUsualOne() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		for damaged in ["", "{", "[1,", "3", "\0"] {
			func read<Content>(_ parse: (Data) throws -> Content) throws -> Content? {
				try write(damaged)
				return UserFile.read(file, failed: { XCTAssertNotNil($1, "\($0)") }, parse)
			}
			XCTAssertNil(try read { try Settings(catalog, json: $0) })
			XCTAssertNil(try read { try JSONDecoder().decode(Settings.Choices.self, from: $0) })
			XCTAssertNil(try read { try JSONDecoder().decode([String].self, from: $0) })
			XCTAssertNil(try read(Aims.checked))
			XCTAssertNil(try read { try Layout(id: "own-a", json: $0) })
		}
		// A mean of no touch divides by nothing.
		try write(#"{"ergopti":{"touches":300,"keys":{"KeyF":{"count":0,"x":0.1,"y":0}}}}"#)
		XCTAssertNil(UserFile.read(file, failed: { _, _ in }, Aims.checked))
		try write(#"{"ergopti":{"touches":300,"keys":{"KeyF":{"count":4,"x":0.1,"y":0}}}}"#)
		XCTAssertNotNil(UserFile.read(file, failed: { error, _ in XCTFail("\(error)") }, Aims.checked))
	}

	func testAFileThatIsNotOursStaysWhereItIs() throws {
		XCTAssertNil(UserFile.read(file, failed: { _, _ in XCTFail("no file is no fault") }) { $0 })
		try write("{")
		XCTAssertNil(UserFile.read(file, movesAside: false, failed: { XCTAssertNil($1) }) { try JSONDecoder().decode([String].self, from: $0) })
		XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
		XCTAssertEqual(UserFile.aside(file), [])
	}

	/// One that does not open now may open later: it is no damaged one. A folder stands for it, which nobody reads as a file.
	func testAFileThatDoesNotOpenStays() throws {
		try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
		var failures = 0
		let found = UserFile.read(file, failed: {
			failures += 1
			XCTAssertNil($1, "\($0)")
		}) { $0 }
		XCTAssertNil(found)
		XCTAssertEqual(failures, 1)
		XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
		XCTAssertEqual(UserFile.aside(file), [])
	}

	/// A damaged list of copies stays no longer than the copies would.
	func testADamagedListLeavesWithTheCopies() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		let now = Date()
		func end(_ days: Int) throws -> Date? {
			var settings = try Settings(catalog)
			settings["clipDays"] = .number(days)
			return Clips.Limits(settings).end(now)
		}
		XCTAssertEqual(try end(7), now - 7 * 86400)
		XCTAssertEqual(try end(-1), now)
		XCTAssertNil(try end(0))
	}

	/// Forgetting takes the damaged versions too, and leaves what was written since.
	func testForgettingTakesTheDamagedOnesToo() throws {
		try write("{")
		_ = UserFile.read(file, failed: { _, _ in }) { try JSONDecoder().decode([String].self, from: $0) }
		try write("[]")
		for date in [-60.0, 60] { try UserFile.forgetAside(file, writtenBy: Date(timeIntervalSinceNow: date)) }
		XCTAssertEqual(UserFile.aside(file), [])
		XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the good one stays")
		try write("{")
		_ = UserFile.read(file, failed: { _, _ in }) { try JSONDecoder().decode([String].self, from: $0) }
		try write("[]")
		try UserFile.forget(file, writtenBy: Date(timeIntervalSinceNow: -60))
		XCTAssertEqual(UserFile.aside(file).count, 1)
		XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
		try UserFile.forget(file, writtenBy: Date(timeIntervalSinceNow: 60))
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
	}

	/// The application may erase a file while the keyboard reads it: there is nothing left to set aside.
	func testADamagedFileThatIsGoneIsNotSetAside() throws {
		try write("{")
		var places: [URL?] = []
		let found: String? = UserFile.read(file, failed: { places.append($1) }) { _ in
			try FileManager.default.removeItem(at: file)
			throw KeyboardDataError("damaged")
		}
		XCTAssertNil(found)
		XCTAssertEqual(places, [nil])
		XCTAssertEqual(UserFile.aside(file), [])
	}

	func testAFolderThatIsNotThereHoldsNothingDamaged() {
		XCTAssertEqual(UserFile.aside(folder.appendingPathComponent("never").appendingPathComponent("learned.tsv")), [])
	}

	/// Bytes that are no text are damage, not a text with holes.
	func testBytesThatAreNoTextAreRefused() throws {
		XCTAssertEqual(try UserFile.text(Data("é".utf8)), "é")
		try Data([0x6D, 0xFF, 0x6F]).write(to: file)
		XCTAssertNil(UserFile.read(file, failed: { XCTAssertNotNil($1, "\($0)") }, UserFile.text))
		XCTAssertEqual(UserFile.aside(file).count, 1)
	}

	/// Half of the words would be written over all of them at the next closing.
	func testADamagedTextIsRefusedWhole() throws {
		let good = "4\t1\tzorblax\nparted\tbon jour\nbanned\tlyon\nday\t12\tzorblax\n"
		let words = try Fixtures.words()
		try words.remember(good)
		XCTAssertEqual(words.learned, good)
		for damage in ["x\t1\tmaison\n", "day\tx\tmaison\n"] {
			XCTAssertThrowsError(try words.remember(good + damage))
			XCTAssertEqual(words.learned, "")
			try words.remember(good)
			XCTAssertEqual(words.learned, good)
		}
	}
}
