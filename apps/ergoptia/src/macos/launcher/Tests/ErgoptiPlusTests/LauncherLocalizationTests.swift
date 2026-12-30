// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherLocalizationTests.swift

// ==============================================================================
// MODULE: Launcher Localization Tests
// DESCRIPTION:
// Which catalog the launcher opens for the languages it is given, and what it
// refuses in one: a file name no locale has, a product nobody defined, an empty
// text and a slot number that points before the first argument.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherLocalizationTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("launcher-locales-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	override func tearDownWithError() throws {
		try FileManager.default.removeItem(at: folder)
	}

	private func write(_ name: String, _ strings: [String: String]) throws {
		try JSONSerialization.data(withJSONObject: strings)
			.write(to: folder.appendingPathComponent(name + ".json"))
	}

	private func load(_ stored: String?, _ preferred: [String] = []) -> LauncherLocalization? {
		LauncherLocalization.load(localesDirectory: folder.path, storedLocale: stored, preferredLanguages: preferred)
	}

	func testTheStoredLocaleThenThePreferredOnesThenEnglish() throws {
		for code in ["en", "fr", "de"] { try write(code, ["code": code]) }
		XCTAssertEqual(load("FR_ca", ["de"])?.localeCode, "fr")
		XCTAssertEqual(load(nil, ["xx-YY", "de-CH", "fr"])?.localeCode, "de")
		XCTAssertEqual(load(nil)?.text("code"), "en")
	}

	/// The code becomes a file name: only two lowercase letters may.
	func testACodeThatIsNotTwoLettersOpensNoFile() throws {
		try write("en", ["code": "en"])
		for name in ["x", "", "a_", "a{", "a1", "_a", ".."] {
			try write(name, ["code": "wrong"])
			XCTAssertEqual(load(name)?.localeCode, "en", "« \(name) » is no locale")
		}
		for edge in ["az", "za"] {
			try write(edge, ["code": edge])
			XCTAssertEqual(load(edge)?.localeCode, edge)
		}
	}

	func testProductPlaceholdersAreFilledAndAnUnknownOneRefusesTheCatalog() throws {
		let (name, product) = try XCTUnwrap(Identifiers.ProductNames.byName.sorted { $0.key < $1.key }.first)
		XCTAssertEqual(LauncherLocalization.fillProductNames(["a": "« {@\(name)} »", "b": "plain {1}"]),
			["a": "« \(product) »", "b": "plain {1}"])
		XCTAssertNil(LauncherLocalization.fillProductNames(["a": "{@nobody}"]))
		try write("en", ["code": "en"])
		try write("fr", ["code": "{@nobody}"])
		XCTAssertEqual(load("fr")?.localeCode, "en")
	}

	func testAnEmptyTextIsMissingAndSlotZeroIsNoArgument() throws {
		try write("en", ["empty": "", "zero": "{0} {1}"])
		let catalog = try XCTUnwrap(load(nil))
		XCTAssertNil(catalog.text("empty"))
		XCTAssertEqual(catalog.text("zero", ["one"]), "{0} one")
	}
}
