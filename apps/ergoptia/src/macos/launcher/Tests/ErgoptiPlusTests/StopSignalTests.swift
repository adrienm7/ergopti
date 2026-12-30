// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/StopSignalTests.swift

// ==============================================================================
// MODULE: Stop Signal Tests
// DESCRIPTION:
// A role may be asked to stop at the very instant it begins to follow the signals
// itself. Another thread installs its listener, so there is a moment when the
// signal has no effect of its own any more and nobody listens yet. A stop sent
// then must end the role like any other, at once and in its normal order.
// ==============================================================================

import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
extension InstalledPhysicalSourceBoundaryTests {
	/// It already holds the installed image and its peer then: it must neither end on the spot nor go on.
	func testAStopAskedAsTheBridgeBeginsToListenIsNeverLost() throws {
		let former = Darwin.signal(SIGTERM, SIG_DFL)
		defer { _ = Darwin.signal(SIGTERM, former) }
		let over = ManagedLocked(false), patience = 10.0, ready = DispatchSemaphore(value: 0)
		let late = ManagedLocked(false)
		Thread.detachNewThread {
			ready.signal()
			while ergopti_signal_disposition_is_default(SIGTERM) == 1 && !over.value {}
			kill(getpid(), SIGTERM)
			let deadline = Date(timeIntervalSinceNow: patience)
			while !over.value && Date() < deadline { usleep(LauncherTimings.testPoll.microseconds) }
			guard !over.value else { return }
			// It was lost: the input ends instead, so that the test does too.
			late.change { $0 = true }
		}
		ready.wait()
		let script = """
		trap ': > asked' TERM
		: > follows
		\(say(prepared))
		while [ ! -e asked ]; do sleep 0.02; done
		\(say(retired))
		exit 0
		"""
		let (said, exit) = try run(script, react: { _ in
			while !over.value && !late.value && self.text("asked") == nil { usleep(LauncherTimings.testPoll.microseconds) }
			return late.value ? "" : nil
		})
		over.change { $0 = true }
		XCTAssertFalse(late.value, "the stop was lost")
		if text("follows") == nil {
			// The program was asked before it could answer: the signal ended it, and it had nothing to retire.
			XCTAssertEqual(exit, 70)
			XCTAssertEqual(said, [])
		} else {
			XCTAssertEqual(exit, 0)
			XCTAssertEqual(said, [prepared, retired])
		}
	}
}
#endif
