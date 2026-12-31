// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportClockTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Clock Tests
// DESCRIPTION:
// The clock the report's waits are counted on: the computer's own, which only goes
// forward, in nanoseconds, and a wait that is over exactly at its limit.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import XCTest
@testable import ErgoptiPlus

final class VHIDReportClockTests: XCTestCase {
	private typealias Clock = OwnedVirtualHIDDaemonReportClock
	private func reference() -> UInt64 {
		var value = timespec()
		XCTAssertEqual(clock_gettime(CLOCK_MONOTONIC, &value), 0)
		return UInt64(value.tv_sec) * 1_000_000_000 + UInt64(value.tv_nsec)
	}

	/// Asked between two looks at the computer's clock, it is never outside them, however short they are.
	func testItIsTheComputersClockInNanoseconds() throws {
		for _ in 0..<20_000 {
			let before = reference(), now = try XCTUnwrap(Clock.now()), after = reference()
			guard before <= now, now <= after else { return XCTFail("\(before) \(now) \(after)") }
		}
	}

	func testAWaitIsOverAtItsLimit() {
		let cases: [(UInt64, UInt64?, Bool)] = [(5, 5, true), (5, 2_000_000_004, true), (5, 2_000_000_005, false), (5, 2_000_000_006, false), (5, 4, false), (5, nil, false)]
		for (start, now, remains) in cases { XCTAssertEqual(Clock.remains(start, now: now), remains, "\(start) \(String(describing: now))") }
		XCTAssertTrue(Clock.remains(5, limit: 1, now: 5)); XCTAssertFalse(Clock.remains(5, limit: 1, now: 6))
	}
}
#endif
