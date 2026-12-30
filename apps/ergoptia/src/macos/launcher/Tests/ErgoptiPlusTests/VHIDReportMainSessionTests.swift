// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMainSessionTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Main Session Tests
// DESCRIPTION:
// The report's launcher leads a session of its own before it starts its helper:
// tried by copies of this process, each in another place among the others.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// A copy of this process. Swift hides the call because the copy keeps one thread only.
@_silgen_name("fork")
private func copyProcess() -> pid_t

final class VHIDReportMainSessionTests: XCTestCase {
	private let system = OwnedVirtualHIDDaemonReportMainOperation.System()

	/// Runs this in a copy of the process and gives back the number it ends with.
	private func inCopy(_ body: () -> Int32) -> Int32 {
		let child = copyProcess()
		if child == 0 { _exit(body()) }
		XCTAssertGreaterThan(child, 0)
		var status: Int32 = 0
		while waitpid(child, &status, 0) < 0 && errno == EINTR {}
		return status & 0x7f == 0 ? status >> 8 : -1
	}
	private static func leads() -> Bool { getsid(0) == getpid() && getpgid(0) == getpid() }

	func testAProcessOfAnotherSessionGetsItsOwn() {
		let isolate = system.isolate
		XCTAssertEqual(inCopy { !Self.leads() && isolate() && Self.leads() ? 7 : 8 }, 7)
	}

	func testAProcessThatLeadsItsSessionKeepsIt() {
		let isolate = system.isolate
		XCTAssertEqual(inCopy { isolate() && isolate() && Self.leads() ? 7 : 8 }, 7)
	}

	/// A process whose parent is gone, at the head of a group of the old session, cannot leave it: it is not isolated.
	func testAProcessThatCannotLeaveItsSessionIsNotIsolated() {
		let isolate = system.isolate
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		defer { Darwin.close(ends[0]) }
		let writer = ends[1]
		XCTAssertEqual(inCopy {
			let parent = getpid()
			if copyProcess() == 0 {
				while getppid() == parent { usleep(LauncherTimings.testFastPoll.microseconds) }
				var answer: UInt8 = setpgid(0, 0) != 0 ? 9 : isolate() ? 8 : 7
				_ = Darwin.write(writer, &answer, 1)
				_exit(0)
			}
			return 0
		}, 0)
		Darwin.close(writer)
		var answer: UInt8 = 0
		XCTAssertEqual(Darwin.read(ends[0], &answer, 1), 1)
		XCTAssertEqual(answer, 7)
	}
}
#endif
