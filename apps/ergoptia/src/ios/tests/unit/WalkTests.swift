// apps/ergoptia/src/ios/tests/unit/WalkTests.swift

import XCTest

@testable import KeyboardCore

/// The help to aim that widens during a walk, once the user asks for it: the cases of WalkTest.java.
final class WalkTests: XCTestCase {
	private static let usual = 30
	private var walk = Walk()
	private var now = 1000.0

	/// Shakes the phone once every so many seconds; what the help to aim becomes.
	private func shaken(every: Double, times: Int, strong: Double) -> Int {
		var time = 0.0
		while time < every * Double(times) - 0.001 {
			now += Walk.period
			let isShake = time.truncatingRemainder(dividingBy: every) < Walk.period - 0.001
			walk.felt(isShake ? Walk.earth + strong : Walk.earth, at: now)
			time += Walk.period
		}
		return walk.reach(WalkTests.usual, at: now)
	}

	func testOnlyAWalkWidens() {
		XCTAssertEqual(shaken(every: 0.54, times: 8, strong: 0.3), WalkTests.usual, "still")
		XCTAssertEqual(shaken(every: 0.54, times: 8, strong: 4), Walk.reach, "walking")
		XCTAssertEqual(walk.reach(0, at: now), 0, "no help stays none")
		XCTAssertEqual(walk.reach(60, at: now), 60, "wider already")
		now += 1.5
		XCTAssertEqual(walk.reach(WalkTests.usual, at: now), WalkTests.usual, "it stopped")
		XCTAssertEqual(shaken(every: 1.5, times: 8, strong: 4), WalkTests.usual, "a train")
		now += 5
		XCTAssertEqual(shaken(every: 0.54, times: 2, strong: 4), WalkTests.usual, "one knock")
	}

	/// While the user walks a likely letter reaches further, and no further once they stop.
	func testTheKeysAreAimedWider() throws {
		let field = Field()
		let model = try Fixtures.model(field, Fixtures.words()) { $0["reach"] = .number(5) }
		model.start(.address)
		let a = try XCTUnwrap(model.board.keys.first { model.value($0, on: []) == "a" })
		let next = try XCTUnwrap(model.board.keys.first { $0.y == a.y && abs($0.x - a.x - a.width) < 0.01 })
		let letter = try XCTUnwrap(model.value(next, on: []))
		func meant() -> String? { model.key(atX: a.x + a.width - 0.2, y: a.y + a.height / 2, likely: [letter: 0.9], time: now)?.code }
		XCTAssertEqual(meant(), a.code)
		XCTAssertEqual(shaken(every: 0.54, times: 8, strong: 4), Walk.reach)
		model.walk = walk
		XCTAssertEqual(meant(), next.code)
		now += 5
		XCTAssertEqual(meant(), a.code)
	}
}
