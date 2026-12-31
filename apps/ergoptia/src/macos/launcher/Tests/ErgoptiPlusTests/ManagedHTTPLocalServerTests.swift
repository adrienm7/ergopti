// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPLocalServerTests.swift

// ==============================================================================
// MODULE: Managed HTTP Local Server Tests
// DESCRIPTION:
// The server the network tests talk to gives back every number it took: all the
// tests of a run share one process.
// ==============================================================================

import CFNetwork
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPLocalServerTests: XCTestCase {
	func testAStoppedServerKeepsNoNumberForItsNextVisitor() throws {
		_ = steadyOpenFileCount()
		let server = try ManagedHTTPLocalServer { _ in Data() }
		let free = nextNumbers(3)
		XCTAssertTrue(server.stop())
		let opened = free.map { _ in Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC) }
		opened.forEach { Darwin.close($0) }
		withExtendedLifetime(server) { XCTAssertEqual(opened, free) }
	}

	func testAServerWhoseAnswerNeverComesIsNotSaidToBeStopped() throws {
		let release = DispatchSemaphore(value: 0)
		let server = try ManagedHTTPLocalServer { _ in release.wait(); return Data() }
		let reading = URLSession.shared.dataTask(with: server.url("/a"))
		reading.resume()
		while server.requests.isEmpty { usleep(LauncherTimings.testFastPoll.microseconds) }
		let answered = DispatchSemaphore(value: 0)
		Thread.detachNewThread { XCTAssertTrue(server.stop()); answered.signal() }
		XCTAssertEqual(answered.wait(timeout: .now() + LauncherTimings.testCensusPoll.seconds), .timedOut)
		release.signal()
		XCTAssertEqual(answered.wait(timeout: .now() + 10), .success)
	}
}
