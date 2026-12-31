// apps/ergoptia/src/ios/tests/unit/SumTests.swift

import XCTest

@testable import KeyboardCore

/// The cases of SumTest.java: both keyboards give the same results.
final class SumTests: XCTestCase {
	private func gives(_ sum: String, _ result: String?, line: UInt = #line) {
		XCTAssertEqual(Sum.result(of: sum, separator: ",", names: (try? Fixtures.rules().sumNames) ?? [:]), result, sum, line: line)
	}

	func testTheUsualOrder() {
		gives("2+3*4=", "14")
		gives("(2+3)*4 =", "20")
		gives("Il reste 100 - 37,5 = ", "62,5")
		gives("Total : 12+3 =", "15")
		gives("- 12+3 =", "15")
		gives("12 × 3 ÷ 4 =", "9")
		gives("3x4=", "12")
		gives("10/4=", "2,5")
		gives("10 : 4 =", "2,5")
		gives("7.5 + 0.1 =", "7.6")
		gives("-3 − -5 =", "2")
		gives("1/3=", "0,333333333333")
		gives("2/3=", "0,666666666667")
		gives("2-2=", "0")
		gives("1 000 000 * 3 =", "3000000")
		XCTAssertEqual(Sum.result(of: "10/4=", separator: ".", names: [:]), "2.5")
	}

	func testPercents() {
		gives("80 + 10% =", "88")
		gives("80 - 25 % =", "60")
		gives("200 * 15% =", "30")
		gives("15% =", "0,15")
	}

	private struct Cases: Decodable {
		struct Case: Decodable {
			let typed: String
			let decimal_comma: Bool?
			let expected: String?
		}

		let vectors: [Case]
	}

	/// The cases of every system, those written by hand and those drawn against an exact calculator.
	func testTheSharedCases() throws {
		let names = try Fixtures.rules().sumNames
		for (file, least) in [("typed_sum", 150), ("typed_sum_random", 300)] {
			let url = Fixtures.out.appendingPathComponent("cases/\(file).cases.json")
			let all = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url)).vectors
			XCTAssertGreaterThan(all.count, least)
			for item in all {
				let separator = item.decimal_comma == false ? "." : ","
				XCTAssertEqual(Sum.result(of: item.typed, separator: separator, names: names), item.expected, item.typed)
			}
		}
	}

	func testWhatIsNoSumGivesNothing() {
		for text in [
			"", "=", "a =", "12 =", "f(2)+3 =", "5/0 =", "1.2.3 + 1 =", "1.000,5 + 1 =", "(2+3 =", "2+ =", "3+4", "- =",
			"9999999999999*9999999999999*9999999999999 ="
		] { gives(text, nil) }
	}
}
