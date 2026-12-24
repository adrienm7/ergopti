// Tests/ErgoptiPlusTests/ManagedHTTPDeadlineMarginTests.swift
// The worker's own deadlines end before its watchdog, so a slow stage is named.

import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPDeadlineMarginTests: XCTestCase {
	/// Field report 2026-12-18: with every internal deadline equal to the
	/// watchdog's, a stalled lookup exited 75 with no terminal frame.
	func testInternalBudgetEndsBeforeTheWatchdog() {
		for budget in [0.2, 1, 4, 15, 120] as [TimeInterval] {
			let inner = managedHTTPInternalBudget(budget)
			XCTAssertGreaterThan(inner, 0)
			XCTAssertLessThan(inner, budget)
			XCTAssertLessThanOrEqual(budget - inner, managedHTTPWatchdogMargin)
		}
		XCTAssertEqual(managedHTTPInternalBudget(15), 14, accuracy: 1e-9)
		XCTAssertEqual(managedHTTPInternalBudget(2), 1.5, accuracy: 1e-9)
	}
}
