// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianBlockedReadTests.swift

// ==============================================================================
// MODULE: Lease Guardian Blocked Read Tests
// DESCRIPTION:
// A pipe under the name of a record or of an answer has no reader and no writer:
// opening it as a file waits for ever. The guardian must pass over it and still
// answer the sessions that are really there.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianBlockedReadTests: XCTestCase {
	func testAPipeUnderARecordsNameNeverStopsTheGuardian() throws {
		let fixture = try LeaseGuardianFixture(), other = String(repeating: "0", count: 32), fences = RecordedFences()
		defer { try? fixture.remove() }
		XCTAssertEqual(mkfifo(fixture.paths.recordPath(token: other), 0o600), 0)
		XCTAssertEqual(mkfifo(fixture.paths.acknowledgementPath(token: String(repeating: "1", count: 32)), 0o600), 0)
		let owner = try fixture.own(fixture.record())
		let guardian = RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, terminateProcess: { _ in }, generation: fixture.generation)
		let scanned = DispatchSemaphore(value: 0)
		DispatchQueue.global(qos: .userInitiated).async {
			_ = guardian.processRecordsOnceForTesting()
			scanned.signal()
		}
		guard scanned.wait(timeout: .now() + 10) == .success else { return XCTFail("the guardian waits on the pipe") }
		XCTAssertEqual(fixture.acknowledgement(), fixture.record().acknowledgement(guardianGeneration: fixture.generation))
		XCTAssertEqual(fences.calls, [])
		Darwin.close(owner)
		LeaseGuardianFixture.until("the session is still watched") { fixture.acknowledgement() == nil }
	}
}
