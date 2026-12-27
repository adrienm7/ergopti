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
}
