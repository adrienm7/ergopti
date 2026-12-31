// apps/ergoptia/src/ios/tests/unit/LineEditTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What moves, copies or opens a line, by the cases Android replays too (LineEditTest.java).
final class LineEditTests: XCTestCase {
	private struct Cases: Decodable {
		struct Case: Decodable {
			let name, does, text: String
			let gives: String?
		}
		let cases: [Case]
	}

	func testTheSharedCases() throws {
		let url = Fixtures.out.appendingPathComponent("cases/line_edit_vectors.json")
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url)).cases
		XCTAssertEqual(Set(cases.map(\.does)), Set(LineEdit.allCases.map(\.rawValue)))
		for item in cases {
			let parts = item.text.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
			let field = Field()
			field.before = parts[0]
			field.after = parts[1]
			let edit = try XCTUnwrap(LineEdit(rawValue: item.does), item.does)
			XCTAssertEqual(edit.run(in: field), item.gives != nil, item.name)
			XCTAssertEqual(field.before + "|" + field.after, item.gives ?? item.text, item.name)
		}
	}

	/// The actions of the layer go through the keyboard as those of a gesture.
	func testTheActions() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words())
		(field.before, field.after) = ("one\ntw", "o")
		XCTAssertNil(model.act("moveup", time: 0))
		XCTAssertEqual(field.before + "|" + field.after, "tw|o\none")
		XCTAssertEqual(model.act("keysleft", time: 0), .mode(.left))
		XCTAssertEqual(model.act("keysright", time: 0), .mode(.right))
		XCTAssertEqual(model.act("keyswide", time: 0), .mode(.standard))
		XCTAssertEqual(model.act("nextlayout", time: 0), .nextLayout)
		XCTAssertEqual(model.act("lineup", time: 0), .moveLine(-1))
		XCTAssertEqual(model.act("paste_plain", time: 0), .paste)
	}
}
