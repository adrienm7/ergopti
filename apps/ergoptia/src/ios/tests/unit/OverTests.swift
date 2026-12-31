// apps/ergoptia/src/ios/tests/unit/OverTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// The digits and the signs over the letters, by the cases Android replays too (OverTest.java).
final class OverTests: XCTestCase {
	private struct Cases: Decodable {
		struct Sign: Decodable {
			let code: String
			let digits, marks: Bool
			let over: String?
		}
		struct Slide: Decodable {
			let up, over, altgr: Bool
			let writes: String
		}
		struct Rise: Decodable {
			let name, code: String
			let x, y: [Float]
			let rises: Bool
		}
		let signs: [Sign]
		let slides: [Slide]
		let rises: [Rise]
	}

	func testTheSharedCases() throws {
		let url = Fixtures.out.appendingPathComponent("cases/over_vectors.json")
		let cases = try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url))
		XCTAssertGreaterThanOrEqual(cases.signs.count, 10)
		for item in cases.signs {
			XCTAssertEqual(Over.sign(item.code, digits: item.digits, signs: item.marks), item.over, item.code)
		}
		XCTAssertEqual(cases.slides.count, 5)
		for item in cases.slides {
			XCTAssertEqual(Over.slide(isUp: item.up, hasOver: item.over, hasAltgr: item.altgr).rawValue, item.writes)
		}
		XCTAssertGreaterThanOrEqual(cases.rises.count, 8)
		for item in cases.rises {
			XCTAssertEqual(Over.rises(item.code, zip(item.x, item.y).map { (x: $0, y: $1) }), item.rises, item.name)
		}
	}

	private func model(_ change: (inout Settings) -> Void) throws -> KeyboardModel {
		try Fixtures.model(Field(), Fixtures.words(), change)
	}

	private func key(_ model: KeyboardModel, _ code: String) throws -> Key {
		try XCTUnwrap(model.board.keys.first { $0.code == code }, code)
	}

	/// Their row is given back, the slide writes the digit and a long press finds it first.
	func testTheDigitsLeaveTheirRowForTheLetters() throws {
		let own = try model { _ in }
		let model = try model { $0[Over.digits] = .flag(true) }
		XCTAssertEqual(model.board.keys.map(\.y).max(), own.board.keys.map(\.y).max().map { $0 - 1 })
		XCTAssertNil(own.over(try key(own, "KeyQ")))
		let first = try key(model, "KeyQ")
		XCTAssertEqual(model.over(first), "1")
		XCTAssertEqual(model.slide(first, isUp: true), .over)
		XCTAssertEqual(model.signs(over: first).dropFirst().first, "1")
		XCTAssertEqual(model.signs(over: first).filter { $0 == "1" }.count, 1)
		XCTAssertEqual(model.rises(first, [(0, 0), (0, -1)]), "1")
		XCTAssertNil(model.rises(first, [(0, 0), (1, 1)]), "a word")
		XCTAssertNil(model.over(try key(model, "KeyA")))
		XCTAssertNil(model.slide(try key(model, "KeyA"), isUp: true), "the slides are off elsewhere")
	}

	/// The signs are a choice apart, and AltGr keeps its slide.
	func testTheSignsStandOverTheOtherRows() throws {
		let model = try model { $0[Over.signs] = .flag(true) }
		let key = try key(model, "KeyA")
		XCTAssertEqual(model.over(key), "@")
		XCTAssertEqual(model.slide(key, isUp: false), model.value(key, on: .altgr) == nil ? .shift : .altgr)
		_ = model.press(try XCTUnwrap(model.board.keys.first { $0.kind == .alt } ?? Key(kind: .alt)), time: 0)
		XCTAssertTrue(model.altgr.isOn)
		XCTAssertNil(model.over(key))
	}
}
