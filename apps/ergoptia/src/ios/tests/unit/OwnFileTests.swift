// apps/ergoptia/src/ios/tests/unit/OwnFileTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// A damaged file of the keyboard never stops it, is never written over, and what it held stays out of the log.
final class OwnFileTests: XCTestCase {
	private var folder = URL(fileURLWithPath: "/")
	private var file: URL { folder.appendingPathComponent("learned.tsv") }
	private var told: [String] = []

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func number() -> Int? {
		OwnFile.read(file, tell: { told.append("\($0) > \($1 ?? "stays")") }) { try JSONDecoder().decode([Int].self, from: $0)[0] }
	}

	private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

	func testAGoodFileIsReadAndStays() throws {
		XCTAssertNil(number())
		try Data("[7]".utf8).write(to: file)
		XCTAssertEqual(number(), 7)
		XCTAssertEqual(try names(), ["learned.tsv"])
		XCTAssertEqual(told, [])
	}

	func testEveryDamagedFileIsKeptUnderItsOwnName() throws {
		let asides = ["learned.tsv.corrupt", "learned.tsv.corrupt.1", "learned.tsv.corrupt.2"]
		for (index, aside) in asides.enumerated() {
			try Data("secret \(index)".utf8).write(to: file)
			XCTAssertNil(number())
			XCTAssertEqual(told.removeLast(), "learned.tsv > \(aside)")
		}
		XCTAssertEqual(try names(), asides)
		for (index, aside) in asides.enumerated() {
			XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(aside), encoding: .utf8), "secret \(index)")
		}
	}

	func testAFileThatCannotMoveStopsNothing() throws {
		try Data("damaged".utf8).write(to: file)
		let read = OwnFile.read(file, tell: { told.append("\($0) > \($1 ?? "stays")") }) { _ -> Int in
			// Gone meanwhile: nothing is left to move.
			try FileManager.default.removeItem(at: file)
			throw KeyboardDataError("damaged")
		}
		XCTAssertNil(read)
		XCTAssertEqual(told, ["learned.tsv > stays"])
	}

	/// The settings of the user are kept aside, and the keyboard opens with those of the catalog.
	func testDamagedSettingsOpenTheKeyboard() throws {
		let catalog = try SettingsCatalog(json: Data(Fixtures.text("settings.json").utf8))
		let file = folder.appendingPathComponent("settings.json")
		func read() throws -> Settings { try Settings(catalog, file: file) { told.append("\($0) > \($1 ?? "stays")") } }
		let usual = try read()
		XCTAssertEqual(try names(), [])
		var chosen = usual
		chosen.layout = "bepo"
		let good = try chosen.encoded()
		try good.write(to: file)
		XCTAssertEqual(try read().layout, "bepo")
		XCTAssertEqual(told, [])
		for damaged in [Data(), good.dropLast(), Data("[]".utf8), Data([0xFF, 0x00])] {
			try damaged.write(to: file)
			XCTAssertEqual(try read().layout, usual.layout)
			XCTAssertEqual(try read().encoded(), try usual.encoded(), "the next opening too")
		}
		XCTAssertEqual(told, ["", ".1", ".2", ".3"].map { "settings.json > settings.json.corrupt\($0)" })
		XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("settings.json.corrupt.1")), good.dropLast())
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
