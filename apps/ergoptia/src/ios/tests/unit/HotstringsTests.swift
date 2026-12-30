// apps/ergoptia/src/ios/tests/unit/HotstringsTests.swift

import XCTest

@testable import KeyboardCore

final class HotstringsTests: XCTestCase {
	/// Every shipped trigger, in four casings and five contexts, against what the web engine answers.
	func testAnswersAsTheWebEngine() throws {
		let hotstrings = try Fixtures.hotstrings(Fixtures.usualFamilies())
		let cases = try String(contentsOf: Fixtures.out.appendingPathComponent("cases.tsv"), encoding: .utf8)
		var count = 0
		var wrong: [String] = []
		for line in cases.split(separator: "\n") {
			let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(Hotstrings.unescape)
			let expected = f[2] == "-1" ? nil : Hotstrings.Edit(remove: Int(f[2])!, insert: f[3], restore: f[4])
			let answer = hotstrings.match(f[0], f[1])
			count += 1
			if answer != expected { wrong.append("\(line) => \(String(describing: answer))") }
		}
		XCTAssertGreaterThan(count, 100_000)
		XCTAssertEqual(wrong.count, 0, wrong.prefix(8).joined(separator: "\n"))
	}

	/// The letters of ASCII change without the tables of Unicode, and as these say.
	func testChangesPlainLettersAsUnicodeDoes() {
		for value in UInt8(0)..<128 {
			let scalar = Unicode.Scalar(value)
			XCTAssertEqual(Casing.lower(String(scalar)), scalar.properties.lowercaseMapping)
			XCTAssertEqual(Casing.upper(String(scalar)), scalar.properties.uppercaseMapping)
		}
		XCTAssertEqual(Casing.lower("ÉTÉ Σ★ß"), "été σ★ß")
		XCTAssertEqual(Casing.upper("été σς★ß"), "ÉTÉ ΣΣ★ß", "a letter that would become two stays")
	}

	func testSuggestsFromTheBeginningInTheCaseTyped() throws {
		let hotstrings = try Fixtures.hotstrings(["french_magickey"])
		let entry = try XCTUnwrap(hotstrings.suggest("Bj", max: 3).first { $0.trigger == "bjr★" })
		XCTAssertEqual(Hotstrings.output(entry, begun: "Bj"), "Bonjour")
		XCTAssertEqual(Hotstrings.output(entry, begun: "BJ"), "BONJOUR")
		XCTAssertTrue(hotstrings.suggest("b", max: 3).isEmpty, "one letter calls for nothing")
	}
}
