// apps/ergoptia/src/ios/tests/unit/CountingTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The widgets read the settings their own way: it must say what the settings themselves say.
final class CountingTests: XCTestCase {
	private let carried = Fixtures.resources.appendingPathComponent("settings.json")

	private func catalog() throws -> Data { try Data(contentsOf: carried) }

	private func settings() throws -> Settings { try Settings(SettingsCatalog(json: catalog())) }

	private func check(_ settings: Settings, line: UInt = #line) throws {
		let counting = try Counting(saved: settings.encoded(), catalog: catalog)
		XCTAssertEqual(counting.isOn, settings.flag("stats"), line: line)
		XCTAssertEqual(counting.erased, settings.forgottenStatistics, line: line)
	}

	func testBeforeAnyChangeTheDefaultIsRead() throws {
		let counting = try Counting(saved: nil, catalog: catalog)
		XCTAssertEqual(counting.isOn, try settings().flag("stats"))
		XCTAssertNil(counting.erased)
		try check(settings())
	}

	func testWhatTheUserChoseIsRead() throws {
		var settings = try settings()
		let usual = settings.flag("stats")
		settings["stats"] = .flag(!usual)
		try check(settings)
		XCTAssertEqual(try Counting(saved: settings.encoded(), catalog: catalog).isOn, !usual)
		settings["stats"] = .flag(usual)
		try check(settings)
	}

	func testWhenTheFiguresWereErasedIsRead() throws {
		var settings = try settings()
		settings.forgottenStatistics = Date(timeIntervalSinceReferenceDate: 5)
		try check(settings)
	}

	func testDamagedDataAreRefused() {
		XCTAssertThrowsError(try Counting(saved: Data("{".utf8), catalog: catalog))
		XCTAssertThrowsError(try Counting(saved: nil) { Data("{\"pages\":[{\"rows\":[{\"id\":\"other\"}]}]}".utf8) })
		XCTAssertThrowsError(try Counting(saved: nil) { Data("{\"pages\":[{\"rows\":[{\"id\":\"stats\",\"default\":\"yes\"}]}]}".utf8) })
	}
}
