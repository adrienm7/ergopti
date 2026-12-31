// apps/ergoptia/src/ios/tests/unit/ExerciseTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class ExerciseTests: XCTestCase {
	private let now = Date(timeIntervalSince1970: 1000)

	func testTheTimeRunsFromTheFirstKeyToTheLastWord() {
		var exercise = Exercise(["un", "deux"])
		XCTAssertEqual(exercise.typed("", now: now), "")
		XCTAssertEqual(exercise.typed("u", now: now + 5), "u")
		XCTAssertEqual(exercise.typed("um", now: now + 6), "um")
		XCTAssertEqual(exercise.at, 0)
		XCTAssertEqual(exercise.typed("un", now: now + 7), "")
		XCTAssertNil(exercise.seconds)
		// A space may come with the word, from the bar of the keyboard.
		XCTAssertEqual(exercise.typed("deux ", now: now + 9), "")
		XCTAssertTrue(exercise.isOver)
		XCTAssertEqual(exercise.seconds, 4)
		XCTAssertEqual(exercise.typed("un", now: now + 20), "un")
		XCTAssertEqual(exercise.seconds, 4)
	}

	func testWithoutWordsItIsOver() {
		XCTAssertTrue(Exercise([]).isOver)
		XCTAssertNil(Exercise([]).seconds)
	}
}
