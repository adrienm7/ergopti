// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/EmbeddedProcessExitTests.swift

// ==============================================================================
// MODULE: Embedded Process Exit Tests
// DESCRIPTION:
// The launcher hears once how the program it embeds ended, from the kernel. A real
// child ends with a status or by a signal, or its watch is given up before.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class EmbeddedProcessExitTests: XCTestCase {
	private let lock = NSLock()
	private var ends: [EmbeddedProcessExit] = []
	private var heard: [EmbeddedProcessExit] { lock.withLock { ends } }

	private func watch(_ child: VHIDReportChild) throws -> EmbeddedProcessExitMonitoring {
		try XCTUnwrap(makeEmbeddedProcessExitMonitor(processIdentifier: child.identifier) { end in self.lock.withLock { self.ends.append(end) } })
	}
	private func rest() { for _ in 0..<30 { usleep(LauncherTimings.testFastPoll.microseconds) } }

	func testTheEndIsHeardOnceAsItWas() throws {
		for (status, end) in [(0, EmbeddedProcessExit.exited(code: 0)), (7, .exited(code: 7)), (nil, .signaled(signal: SIGKILL))] as [(Int32?, EmbeddedProcessExit)] {
			ends = []
			let child = try VHIDReportChild()
			let files = steadyOpenFileCount()
			let monitor = try watch(child)
			rest()
			XCTAssertEqual(heard, [], "it is still there")
			if let status { child.end(status) } else { child.kill() }
			let deadline = ProcessInfo.processInfo.systemUptime + 10
			while heard.isEmpty && ProcessInfo.processInfo.systemUptime < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
			rest()
			XCTAssertEqual(heard, [end])
			monitor.cancel()
			assertOpenFiles(comeBackTo: files - 1, "\(end): the child's own end is closed too")
		}
	}

	func testAWatchGivenUpHearsNothing() throws {
		for dropped in [false, true] {
			let child = try VHIDReportChild()
			let files = steadyOpenFileCount()
			var monitor: EmbeddedProcessExitMonitoring? = try watch(child)
			if dropped { monitor = nil } else { monitor?.cancel(); monitor?.cancel() }
			assertOpenFiles(comeBackTo: files, "its file is closed")
			child.end(3)
			rest()
			XCTAssertEqual(heard, [], "\(dropped)")
			XCTAssertEqual(monitor == nil, dropped)
		}
	}

	func testAProcessThatIsNotThereIsNotWatched() {
		XCTAssertNil(makeEmbeddedProcessExitMonitor(processIdentifier: -1) { _ in XCTFail("nobody ended") })
	}

	func testAStatusIsReadAsTheKernelWritesIt() {
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(0xff00), .exited(code: 255))
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(0x0009), .signaled(signal: 9))
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(0x0089), .signaled(signal: 9), "with a core file")
		XCTAssertEqual(decodeEmbeddedProcessWaitStatus(0x137f), .unavailable(errorCode: EPROTO), "stopped, not ended")
	}
}
#endif
