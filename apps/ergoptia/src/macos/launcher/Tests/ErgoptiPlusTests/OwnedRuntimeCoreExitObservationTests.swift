// Tests/ErgoptiPlusTests/OwnedRuntimeCoreExitObservationTests.swift

// ==============================================================================
// MODULE: Core Exit Observation Tests
// DESCRIPTION:
// Watches children this test starts itself: what the observation answers while
// they run, once they ended, once it was retired, and what it does with the
// descriptor it holds.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreExitObservationTests: XCTestCase {
	private typealias Observation = OwnedRuntimeCoreExitObservation
	private var children: [pid_t] = []

	/// On Linux the first timer of each clock opens a file that stays: opened by another thread in the middle of a
	/// test, it would take the number an observation has just closed.
	override func setUp() {
		let fired = DispatchSemaphore(value: 0)
		DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(1)) { fired.signal() }
		DispatchQueue.global().asyncAfter(wallDeadline: .now() + .milliseconds(1)) { fired.signal() }
		for _ in 0..<2 { XCTAssertEqual(fired.wait(timeout: .now() + 30), .success) }
	}

	override func tearDown() {
		children.forEach(end)
		children = []
	}

	/// A child of this test, left uncollected until `end`, so that its exit can still be read.
	private func child() throws -> pid_t {
		var process = pid_t()
		let arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("30"), nil]
		let environment: [UnsafeMutablePointer<CChar>?] = [nil]
		defer { arguments.forEach { free($0) } }
		XCTAssertEqual(posix_spawn(&process, "/bin/sleep", nil, nil, arguments, environment), 0)
		children.append(try XCTUnwrap(process > 0 ? process : nil))
		return process
	}
	/// Ends and collects one of this test's children, once.
	private func end(_ process: pid_t) {
		guard let index = children.firstIndex(of: process) else { return }
		children.remove(at: index)
		kill(process, SIGKILL)
		var status: Int32 = 0
		while waitpid(process, &status, 0) == -1 && errno == EINTR {}
	}
	/// The exit notice is queued by the kernel: it is read within a bounded wait.
	private func settled(_ observation: Observation) -> Observation.State {
		for _ in 0..<500 where observation.observe() == .waiting { usleep(LauncherTimings.testPoll.microseconds) }
		return observation.observe()
	}
	private func descriptor(_ observation: Observation) throws -> Int32 {
		try XCTUnwrap(Mirror(reflecting: observation).children.first { $0.label == "descriptor" }?.value as? Int32)
	}
	private func isOpen(_ number: Int32) -> Bool { fcntl(number, F_GETFD) != -1 }

	func testARunningChildIsWaitedForAndItsExitStays() throws {
		let process = try child()
		let observation = try XCTUnwrap(Observation.attach(process: process))
		XCTAssertEqual(observation.observe(), .waiting)
		XCTAssertEqual(kill(process, SIGKILL), 0)
		XCTAssertEqual(settled(observation), .exited)
		XCTAssertEqual(observation.observe(), .exited)
		XCTAssertTrue(observation.retire())
		XCTAssertEqual(observation.observe(), .exited, "retiring does not forget the exit")
	}

	func testARetiredObservationReadsNothingMore() throws {
		let observation = try XCTUnwrap(Observation.attach(process: try child()))
		let number = try descriptor(observation)
		XCTAssertTrue(observation.retire())
		XCTAssertFalse(isOpen(number))
		XCTAssertEqual(observation.observe(), .retired)
		XCTAssertTrue(observation.retire())
	}

	func testNoProcessIsNotObserved() throws {
		let gone = try child()
		end(gone)
		XCTAssertNil(Observation.attach(process: gone))
		XCTAssertNil(Observation.attach(process: 0))
		XCTAssertNil(Observation.attach(process: -1))
	}

	func testADescriptorNumberedZeroIsAsGoodAsAnother() throws {
		let process = try child()
		let saved = dup(STDIN_FILENO)
		XCTAssertGreaterThan(saved, 0)
		defer { dup2(saved, STDIN_FILENO); close(saved) }
		close(STDIN_FILENO)
		let observation = try XCTUnwrap(Observation.attach(process: process))
		XCTAssertEqual(try descriptor(observation), STDIN_FILENO)
		XCTAssertTrue(observation.retire())
	}

	func testAQueueThatCannotBeReadIsARefusalThatStays() throws {
		let observation = try XCTUnwrap(Observation.attach(process: try child()))
		let number = try descriptor(observation)
		let nothing = open("/dev/null", O_RDONLY)
		XCTAssertGreaterThanOrEqual(nothing, 0)
		XCTAssertEqual(dup2(nothing, number), number)
		close(nothing)
		XCTAssertEqual(observation.observe(), .refused)
		XCTAssertEqual(observation.observe(), .refused)
		XCTAssertTrue(observation.retire())
		XCTAssertEqual(observation.observe(), .retired)
	}

	func testAFailedCloseStaysFailedAndTheNumberIsNeverClosedAgain() throws {
		let observation = try XCTUnwrap(Observation.attach(process: try child()))
		let number = try descriptor(observation)
		XCTAssertEqual(close(number), 0)
		XCTAssertFalse(observation.retire())
		let other = open("/dev/null", O_RDONLY)
		XCTAssertGreaterThanOrEqual(other, 0)
		defer { close(other) }
		XCTAssertFalse(observation.retire())
		XCTAssertTrue(isOpen(other), "whoever holds the number now keeps it")
	}

	func testADroppedObservationClosesItsDescriptor() throws {
		let process = try child()
		var observation = Observation.attach(process: process)
		let number = try descriptor(try XCTUnwrap(observation))
		XCTAssertTrue(isOpen(number))
		observation = nil
		XCTAssertNil(observation)
		XCTAssertFalse(isOpen(number))
	}
}
