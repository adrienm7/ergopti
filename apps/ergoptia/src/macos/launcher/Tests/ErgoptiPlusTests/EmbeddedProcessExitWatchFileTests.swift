// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/EmbeddedProcessExitWatchFileTests.swift

// ==============================================================================
// MODULE: Embedded Process Exit Watch File Tests
// DESCRIPTION:
// A watch on the embedded program holds one file of the system, whatever its
// kind, and gives it back once the end was heard or the watch given up. A watch
// that could not be placed is written in the launcher's log.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class EmbeddedProcessExitWatchFileTests: XCTestCase {
	/// Every open descriptor, those of no file type among them: a process watch is one.
	private func open() -> Int { (0..<4_096).filter { fcntl($0, F_GETFD) != -1 }.count }
	private func assertOpen(comesBackTo count: Int, _ message: String, line: UInt = #line) {
		let deadline = ProcessInfo.processInfo.systemUptime + 5
		while open() != count && ProcessInfo.processInfo.systemUptime < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertEqual(open(), count, message, line: line)
	}

	func testAWatchHoldsOneFileUntilItIsOverOrGivenUp() throws {
		let child = try VHIDReportChild()
		// The dispatch machinery opens its own files at its first use.
		makeEmbeddedProcessExitMonitor(processIdentifier: child.identifier) { _ in }?.cancel()
		usleep(LauncherTimings.testGuardianRetireSettle.microseconds)
		let before = open()
		for dropped in [false, true] {
			var monitor = makeEmbeddedProcessExitMonitor(processIdentifier: child.identifier) { _ in XCTFail("given up") }
			XCTAssertEqual(open(), before + 1)
			if dropped { monitor = nil } else { monitor?.cancel() }
			assertOpen(comesBackTo: before, "given up, dropped: \(dropped)")
		}
		let heard = expectation(description: "the end")
		let monitor = makeEmbeddedProcessExitMonitor(processIdentifier: child.identifier) { _ in heard.fulfill() }
		child.kill()
		wait(for: [heard], timeout: 10)
		// Ending the child closes the one pipe end the test held for it: the watch's file is gone too.
		assertOpen(comesBackTo: before - 1, "heard, and the watch still held by its owner")
		XCTAssertNotNil(monitor)
	}

	func testAWatchThatCannotBePlacedIsWrittenInTheLog() throws {
		let pid: pid_t = -424_242
		XCTAssertNil(makeEmbeddedProcessExitMonitor(processIdentifier: pid) { _ in XCTFail("nobody ended") })
		let log = String(decoding: try Data(contentsOf: URL(fileURLWithPath: LauncherLog.filePath)), as: UTF8.self)
		XCTAssertTrue(log.contains("process exit monitor attach failed for pid \(pid)"))
	}
}
#endif
