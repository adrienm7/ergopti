// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/EmbeddedProcessExitOwnerTests.swift

// ==============================================================================
// MODULE: Embedded Process Exit Owner Tests
// DESCRIPTION:
// A watch that is over or given up keeps nothing of the one who asked for it, even
// when that one still holds the watch.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class EmbeddedProcessExitOwnerTests: XCTestCase {
	private final class Owner { var heard = 0 }

	private func watch(_ child: VHIDReportChild, _ owner: Owner, _ heard: XCTestExpectation? = nil) throws -> EmbeddedProcessExitMonitoring {
		try XCTUnwrap(makeEmbeddedProcessExitMonitor(processIdentifier: child.identifier) { _ in owner.heard += 1; heard?.fulfill() })
	}

	func testAWatchThatIsOverKeepsNothingOfItsOwner() throws {
		for ended in [false, true] {
			let child = try VHIDReportChild()
			weak var kept: Owner?
			let monitor: EmbeddedProcessExitMonitoring
			do {
				let owner = Owner(), heard = expectation(description: "the end")
				kept = owner
				if ended {
					monitor = try watch(child, owner, heard)
					child.kill()
					wait(for: [heard], timeout: 10)
				} else {
					heard.fulfill()
					wait(for: [heard], timeout: 10)
					monitor = try watch(child, owner)
					XCTAssertNotNil(kept)
					monitor.cancel()
					child.kill()
				}
			}
			let deadline = ProcessInfo.processInfo.systemUptime + 5
			while kept != nil && ProcessInfo.processInfo.systemUptime < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
			XCTAssertNil(kept, "ended: \(ended)")
			withExtendedLifetime(monitor) {}
		}
	}
}
