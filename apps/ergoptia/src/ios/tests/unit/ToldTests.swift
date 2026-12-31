// apps/ergoptia/src/ios/tests/unit/ToldTests.swift

import Foundation
import XCTest

@testable import KeyboardCore

final class ToldTests: XCTestCase {
	/// Noon, so that some hours more or less stay in the day wherever the test runs.
	private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12))!
	private let hour = 3600.0

	private var typed: Statistics {
		var statistics = Statistics()
		statistics.days["2026-12-30", default: Statistics.Day()].keys = 10
		return statistics
	}

	private func told(_ copy: Told.Copy?, counts: Bool = true, erased: Date? = nil) -> Told {
		Told(copy, counts: counts, erased: erased, now: now)
	}

	func testWithoutFiguresTheReasonIsSaid() {
		XCTAssertEqual(told(nil), .apart)
		XCTAssertEqual(told(.missing), .never)
		XCTAssertEqual(told(.missing, erased: now), .erased)
		XCTAssertEqual(told(.damaged), .unreadable)
		XCTAssertEqual(told(.read(Statistics(), written: now)), .nothing)
		for one in [told(nil), told(.missing), told(.missing, erased: now), told(.damaged), told(.read(Statistics(), written: now))] {
			XCTAssertNil(one.statistics)
			XCTAssertFalse(one.knowsToday)
		}
	}

	func testCountingTurnedOffIsSaidBeforeTheOldFigures() {
		XCTAssertEqual(told(.read(typed, written: now), counts: false), .off)
		XCTAssertEqual(told(.missing, counts: false), .off)
		XCTAssertNil(told(.read(typed, written: now), counts: false).statistics)
		// Without a folder in common the settings are not known either.
		XCTAssertEqual(told(nil, counts: false), .apart)
	}

	func testFiguresOfTodayAreFresh() {
		let one = told(.read(typed, written: now - hour))
		XCTAssertEqual(one, .fresh(typed))
		XCTAssertEqual(one.statistics, typed)
		XCTAssertTrue(one.knowsToday)
	}

	func testFiguresOfYesterdaySayNothingOfToday() {
		let written = now - 24 * hour
		let one = told(.read(typed, written: written))
		XCTAssertEqual(one, .old(typed, since: written))
		XCTAssertEqual(one.statistics, typed)
		XCTAssertFalse(one.knowsToday)
	}

	func testTheDayTurnsAtMidnight() {
		let midnight = Calendar.current.startOfDay(for: now)
		XCTAssertTrue(told(.read(typed, written: midnight)).knowsToday)
		XCTAssertFalse(told(.read(typed, written: midnight - 1)).knowsToday)
	}

	func testTodayGoesWhenTheDayEnds() {
		let end = Told.dayEnds(after: now)
		let copy = Told.Copy.read(typed, written: now)
		XCTAssertTrue(Told(copy, counts: true, erased: nil, now: end - 1).knowsToday)
		XCTAssertEqual(Told(copy, counts: true, erased: nil, now: end), .old(typed, since: now))
	}

	func testAClockSetBackKeepsTheLastFigures() {
		XCTAssertEqual(told(.read(typed, written: now + 48 * hour)), .fresh(typed))
	}

	func testWhatWasErasedNeverComesBack() {
		XCTAssertEqual(told(.read(typed, written: now - hour), erased: now), .erased)
		XCTAssertEqual(told(.read(typed, written: now), erased: now), .erased)
		XCTAssertEqual(told(.read(typed, written: now), erased: now - hour), .fresh(typed))
	}
}
