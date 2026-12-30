// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/StoppedGuardianSystemTests.swift

// ==============================================================================
// MODULE: Stopped Guardian System Tests
// DESCRIPTION:
// The real answers behind a bridge that waits for the guardian it started: it
// waits the time asked, and never gives the child up by itself.
// ==============================================================================

import Foundation
import XCTest
@testable import ErgoptiPlus

final class StoppedGuardianSystemTests: XCTestCase {
	func testTheSystemWaitsTheTimeAskedAndNeverGivesUp() {
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertTrue(StoppedGuardianSystem().pause(LauncherTimings.testPoll.microseconds))
		XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - began, Double(LauncherTimings.testPoll.microseconds) / 1_000_000)
	}
}
