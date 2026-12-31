// apps/ergoptia/src/ios/tests/unit/CatalogueTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The texts of the application in the language of the phone: the cases both phones answer alike (languages_vectors.json).
final class CatalogueTests: XCTestCase {
	private struct Cases: Decodable {
		struct Choice: Decodable {
			let phone: [String]
			let answer: String
		}
		let languages: [String]
		let choices: [Choice]
		let catalogues: [String: [String]]
		let counts: [String: [String: String]]
	}

	private func cases() throws -> Cases {
		try JSONDecoder().decode(Cases.self, from: Data(contentsOf: Fixtures.out.appendingPathComponent("cases/languages_vectors.json")))
	}

	func testTheApplicationSpeaksTheFirstLanguageOfThePhoneItKnows() throws {
		let cases = try cases()
		XCTAssertGreaterThan(cases.choices.count, 10)
		for choice in cases.choices {
			XCTAssertEqual(Catalogue.language(cases.languages, phone: choice.phone), choice.answer, "\(choice.phone)")
		}
	}

	func testEachLanguageCountsInItsOwnWay() throws {
		let cases = try cases()
		XCTAssertEqual(cases.catalogues.count, 8)
		for (code, lines) in cases.catalogues {
			let catalogue = Catalogue(Data(lines.joined(separator: "\n").utf8))
			XCTAssertEqual(catalogue.text(0), lines[1])
			for (number, form) in try XCTUnwrap(cases.counts[code]) {
				XCTAssertEqual(catalogue.text(1, count: try XCTUnwrap(Int(number))), "\(code) \(form)", number)
			}
		}
	}
}
