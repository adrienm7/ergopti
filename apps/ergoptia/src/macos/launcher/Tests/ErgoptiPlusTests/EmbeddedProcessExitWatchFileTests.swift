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
	/// The dispatch library may open or close a file of its own at any moment: many watches at once tell theirs from
	/// it, with half of them as the line between held and given back.
	private static let watches = 8
	private static let half = watches / 2

	private func assertGivenBack(since count: Int, _ message: String, line: UInt = #line) {
		let deadline = ProcessInfo.processInfo.systemUptime + 5
		while open() >= count + Self.half && ProcessInfo.processInfo.systemUptime < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertLessThan(open(), count + Self.half, message, line: line)
	}

	func testAWatchHoldsOneFileUntilItIsGivenUp() throws {
		let child = try VHIDReportChild()
		for dropped in [false, true] {
			let before = open()
			var monitors = (0..<Self.watches).map { _ in
				makeEmbeddedProcessExitMonitor(processIdentifier: child.identifier) { _ in XCTFail("given up") }
			}
			XCTAssertFalse(monitors.contains { $0 == nil })
			XCTAssertTrue((before + Self.half..<before + Self.watches + Self.half).contains(open()), "one file each")
			if dropped { monitors = [] } else { monitors.forEach { $0?.cancel() } }
			assertGivenBack(since: before, "given up, dropped: \(dropped)")
			monitors = []
		}
	}

	func testAWatchGivesItsFileBackOnceTheEndIsHeard() throws {
		let before = open()
		var monitors: [EmbeddedProcessExitMonitoring?] = []
		for _ in 0..<Self.watches {
			let child = try VHIDReportChild(), heard = expectation(description: "the end")
			monitors.append(makeEmbeddedProcessExitMonitor(processIdentifier: child.identifier) { _ in heard.fulfill() })
			child.kill()
			wait(for: [heard], timeout: 10)
		}
		assertGivenBack(since: before, "heard, and the watches still held by their owner")
		XCTAssertFalse(monitors.contains { $0 == nil })
	}

	func testAWatchThatCannotBePlacedIsWrittenInTheLog() throws {
		let pid: pid_t = -424_242
		XCTAssertNil(makeEmbeddedProcessExitMonitor(processIdentifier: pid) { _ in XCTFail("nobody ended") })
		let log = String(decoding: try Data(contentsOf: URL(fileURLWithPath: LauncherLog.filePath)), as: UTF8.self)
		XCTAssertTrue(log.contains("process exit monitor attach failed for pid \(pid)"))
	}
}
#endif
