// apps/ergoptia/src/ios/tests/unit/GesturesTests.swift

import XCTest

@testable import KeyboardCore

/// Fingers that fall together: which way they went, and what a finger of nobody changes.
final class GesturesTests: XCTestCase {
	func testTheWayOfAMove() {
		for (dx, dy, move) in [
			(30.0, 10.0, Move.right), (-30, 10, .left), (10, 30, .down), (10, -30, .up), (26, 0, .right), (20, -20, nil), (0, 25.9, nil)
		] as [(Double, Double, Move?)] {
			XCTAssertEqual(Move(dx: dx, dy: dy), move, "\(dx) \(dy)")
		}
	}

	private func pair() -> FingerGroup<Int> {
		var group = FingerGroup<Int>()
		XCTAssertTrue(group.join(2, x: 50, y: 0, at: 0.05, first: (1, 0, 0, 0)))
		return group
	}

	func testTheFingersOfTheGroupAreCounted() {
		var group = pair()
		XCTAssertEqual(group.count, 2)
		XCTAssertTrue(group.contains(1) && group.contains(2))
		XCTAssertFalse(group.contains(3))
		XCTAssertTrue(group.join(3, x: 90, y: 0, at: 0.06, first: nil))
		XCTAssertFalse(group.join(4, x: 120, y: 0, at: 0.06, first: nil), "a hand of four does nothing")
		XCTAssertEqual(group.count, 3)
	}

	func testAFingerOfAnotherGroupChangesNothing() {
		var group = pair()
		XCTAssertEqual(group.move(9, x: 100, y: 0), .waits)
		XCTAssertEqual(group.lift(9, at: 0.1, hasTap: { _ in true }), .waits)
		XCTAssertEqual(group.move(1, x: 0, y: -40), .waits, "the other one has not moved")
		XCTAssertEqual(group.move(2, x: 50, y: -40), .gesture(.up))
		XCTAssertTrue(group.isEmpty)
	}

	func testFingersTheSystemTookWriteNothing() {
		var group = pair()
		group.clear()
		XCTAssertTrue(group.isEmpty)
		XCTAssertEqual(group.lift(1, at: 0.1, hasTap: { _ in true }), .waits)
	}
}
