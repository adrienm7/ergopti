// apps/ergoptia/src/ios/tests/unit/TipWidthsTests.swift

import XCTest

@testable import KeyboardCore

final class TipWidthsTests: XCTestCase {
	func testOffersThatFitKeepTheirWidth() {
		XCTAssertNil(TipWidths.most([100, 80, 90], room: 270))
		XCTAssertNil(TipWidths.most([], room: 0))
		// The fourth one is reached by sliding: it does not press on the others.
		XCTAssertNil(TipWidths.most([100, 80, 90, 400], room: 270))
	}

	func testLongOffersShareWhatTheShortOnesLeave() {
		XCTAssertEqual(TipWidths.most([50, 200, 300], room: 250), 100)
		XCTAssertEqual(TipWidths.most([300, 300, 300], room: 240), 80)
		XCTAssertEqual(TipWidths.most([400], room: 240), 240)
	}

	func testOffersShareWhatTheyLeave() {
		XCTAssertEqual(TipWidths.all([50, 70], width: 180, gap: 6, fills: true), [77, 97])
		XCTAssertEqual(TipWidths.all([50, 70], width: 180, gap: 6, fills: false), [50, 70])
		XCTAssertEqual(TipWidths.all([50, 70], width: 1000, gap: 6, fills: true), [90, 110], "a wide screen makes no giant of a word")
		XCTAssertEqual(TipWidths.all([50], width: 180, gap: 6, fills: true), [50], "one alone keeps its width")
	}

	func testLongOffersAreCutAndTheFourthIsNot() {
		XCTAssertEqual(TipWidths.all([50, 200, 300, 90], width: 262, gap: 6, fills: true), [50, 100, 100, 90])
		XCTAssertEqual(TipWidths.all([120, 90, 800], width: 260, gap: 6, fills: true), [120, 90, 260], "one left out is whole once slid to")
	}

	func testAnOfferAloneStandsInTheMiddleOfTheBar() {
		XCTAssertEqual(TipWidths.start(of: 100, from: 40, place: 300, bar: 400), 110)
		XCTAssertEqual(TipWidths.start(of: 290, from: 80, place: 300, bar: 400), 0, "it never leaves its place")
		XCTAssertEqual(TipWidths.start(of: 200, from: 0, place: 220, bar: 400), 20)
	}
}
