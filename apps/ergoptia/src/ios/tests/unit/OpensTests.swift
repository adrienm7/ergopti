// apps/ergoptia/src/ios/tests/unit/OpensTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

/// What stands in the place of the letters, on both phones alike (opening.cases.json, which says how a case reads).
final class OpensTests: XCTestCase {
	private struct Case: Decodable {
		let chosen, opens: String
		let last: String?
		let untouched, other, keyboard, again, busy, refused: Bool?
	}
	private struct Cases: Decodable { let cases: [Case] }

	func testTheSharedCases() throws {
		let file = try Data(contentsOf: Fixtures.out.appendingPathComponent("cases/opening.cases.json"))
		let cases = try JSONDecoder().decode(Cases.self, from: file).cases
		XCTAssertGreaterThan(cases.count, 15)
		for one in cases {
			var moment = Opens.Moment()
			(moment.isUntouched, moment.isOther) = (one.untouched ?? false, one.other ?? false)
			(moment.hasKeys, moment.isAgain) = (one.keyboard ?? false, one.again ?? false)
			(moment.isBusy, moment.isRefused) = (one.busy ?? false, one.refused ?? false)
			XCTAssertEqual(Opens.panel(one.chosen, last: one.last ?? "letters", moment).rawValue, one.opens, "\(one)")
		}
	}

	func testAnUnknownPanelIsTheLetters() {
		XCTAssertEqual(Opens.panel("last", last: "gone", .init()), .letters)
	}

	func testTheButtonAndThePageOfAPanel() {
		for (kind, page) in [(KeyKind.emoji, Page.emojis), (.clips, .clips)] {
			XCTAssertEqual(Opens(kind)?.page, page)
			XCTAssertEqual(Opens(page), Opens(kind))
		}
		XCTAssertNil(Opens(KeyKind.undo))
		XCTAssertNil(Opens(Page.layouts))
		XCTAssertNil(Opens.letters.page)
		XCTAssertNil(Opens.dictation.page)
	}

	func testTheSameFieldSecondsLater() {
		XCTAssertFalse(Opens.isAgain("a", left: nil, now: 10))
		XCTAssertTrue(Opens.isAgain("a", left: ("a", 8), now: 10))
		XCTAssertFalse(Opens.isAgain("a", left: ("a", 2), now: 10))
		XCTAssertFalse(Opens.isAgain("b", left: ("a", 8), now: 10))
	}
}
