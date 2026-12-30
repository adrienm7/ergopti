// apps/ergoptia/src/ios/tests/unit/TextCaseTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// Capitals and small letters, and Shift held on a word, on the cases the computers and Android replay.
final class TextCaseTests: XCTestCase {
	private typealias Case = [String: Any]

	private static let fields = ["upper", "lower", "next"]

	private static func cased(_ field: String, _ text: String) -> String {
		switch field {
		case "upper": return Casing.capitals(text)
		case "lower": return Casing.small(text)
		default: return Casing.next(text)
		}
	}

	func testEveryCase() throws {
		let url = Fixtures.corpus.appendingPathComponent("text_case/vectors.json")
		let file = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Case)
		// What the phones give today where it is not the shared rule: each must still be so, the list only shrinks.
		var today: [String: String] = [:]
		for d in try XCTUnwrap(file["phone_differences"] as? [Case]) {
			let key = "\(try XCTUnwrap(d["id"] as? String)) \(try XCTUnwrap(d["field"] as? String))"
			today[key] = try XCTUnwrap(d["today"] as? String)
		}
		let vectors = try XCTUnwrap(file["vectors"] as? [Case])
		for v in vectors {
			let id = try XCTUnwrap(v["id"] as? String)
			let input = try XCTUnwrap(v["input"] as? String)
			for field in Self.fields {
				let expected = today.removeValue(forKey: "\(id) \(field)") ?? (v[field] as? String)
				XCTAssertEqual(Self.cased(field, input), expected, "\(id) \(field)")
			}
		}
		XCTAssertTrue(today.isEmpty, "phone_differences names no vector: \(today.keys.sorted())")
		XCTAssertGreaterThanOrEqual(vectors.count, 12, "the corpus holds cases")
	}
}
