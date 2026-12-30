// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianPatienceTests.swift

// ==============================================================================
// MODULE: Lease Guardian Patience Tests
// DESCRIPTION:
// What a keyboard session does while its guardian does not answer yet, and what
// it lets go afterwards. A session waits up to three seconds at every start: it
// must not take a whole processor for it, and it must never close a file that
// took the number of one of its own.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianPatienceTests: XCTestCase {
	private var fixture: LeaseGuardianFixture!

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws { try fixture.removeOnceIdle() }

	/// The processor time this thread has used, in seconds.
	private func threadSeconds() -> Double {
		var time = timespec()
		XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time), 0)
		return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
	}
	/// Arms a session that gets no answer in time, and checks how it waited.
	private func assertWaitsQuietly(_ name: String, line: UInt = #line) {
		let session = fixture.registration(timeout: 0.6)
		let began = ProcessInfo.processInfo.systemUptime, used = threadSeconds()
		XCTAssertFalse(session.arm(), name, line: line)
		XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - began, 0.6, name, line: line)
		XCTAssertLessThan(threadSeconds() - used, 0.3, "\(name): it sleeps between two looks", line: line)
		XCTAssertEqual(fixture.records, [], name, line: line)
	}

	func testASessionWaitsForItsGuardianWithoutBurningTheProcessor() throws {
		assertWaitsQuietly("no guardian at work")
		try fixture.startGuardian()
		assertWaitsQuietly("a guardian that does not answer")
		XCTAssertEqual(ergoptiFlock(fixture.gate, LOCK_EX | LOCK_NB), 0)
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: self.fixture.generation) }
		assertWaitsQuietly("an answer while the guardian holds its gate")
		XCTAssertEqual(answered.wait(timeout: .now() + 5), .success)
	}

	/// A second end must not close whatever file has taken the freed numbers since.
	func testASessionEndedTwiceClosesNothingOfAnyoneElse() throws {
		try fixture.startGuardian()
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: self.fixture.generation) }
		let session = fixture.registration()
		XCTAssertTrue(session.arm())
		XCTAssertEqual(answered.wait(timeout: .now() + 5), .success)
		let held = session.childCloseDescriptors
		XCTAssertEqual(held.count, 3, "its record, the guardian's lock and the gate")
		session.closePreservingAbandonment()
		XCTAssertEqual(session.childCloseDescriptors, [])
		let null = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
		XCTAssertGreaterThanOrEqual(null, 0)
		for descriptor in held where descriptor != null { XCTAssertEqual(dup2(null, descriptor), descriptor) }
		session.closePreservingAbandonment()
		session.retireAfterFence()
		for descriptor in held { XCTAssertNotEqual(fcntl(descriptor, F_GETFD), -1, "descriptor \(descriptor)") }
		for descriptor in Set(held + [null]) { Darwin.close(descriptor) }
	}

	func testAnEndedSessionWritesNothingMore() throws {
		try fixture.startGuardian()
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: self.fixture.generation) }
		let session = fixture.registration()
		XCTAssertTrue(session.arm())
		XCTAssertEqual(answered.wait(timeout: .now() + 5), .success)
		XCTAssertTrue(session.beginLiveTransport())
		session.endLiveTransport()
		session.closePreservingAbandonment()
		XCTAssertFalse(session.beginLiveTransport(), "nothing orders this write against the guardian any more")
		XCTAssertFalse(session.guardianStillPresent())
	}
}
