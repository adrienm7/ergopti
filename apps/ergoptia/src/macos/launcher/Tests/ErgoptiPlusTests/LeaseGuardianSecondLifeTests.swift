// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianSecondLifeTests.swift

// ==============================================================================
// MODULE: Lease Guardian Second Life Tests
// DESCRIPTION:
// What comes right after an end: a guardian that starts while another one takes
// its place, a session armed again once it gave everything back, and the lines of
// the log for two events within one second, each of which must be there.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianSecondLifeTests: XCTestCase {
	private var fixture: LeaseGuardianFixture!
	private let fences = RecordedFences()

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws {
		fixture.waitForNoGuardian()
		try fixture.removeOnceIdle()
	}

	private func guardian(probed: @escaping () -> Void = {}, contended: @escaping () -> Void = {},
		ended: DispatchSemaphore? = nil) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/absent/shared", ownedCLIPath: "/absent/owned",
			terminateProcess: { _ in ended?.signal() }, activationGateRetrySleep: { _ in }, singletonProbeObserved: probed,
			singletonContentionObserved: contended, generation: fixture.generation)
	}
	/// How many lines of the launcher's log hold these words.
	private func lines(_ words: String) -> Int {
		let text = FileManager.default.contents(atPath: LauncherLog.filePath).map { String(decoding: $0, as: UTF8.self) } ?? ""
		return text.split(separator: "\n").filter { $0.contains(words) }.count
	}
	private func skipWithoutALog() throws {
		try XCTSkipIf(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
			"the guardian writes no line under this test runner")
	}

	/// Two guardians must never both believe they watch the keyboard.
	func testAGuardianLeavesToAnotherThatCameWhileItWaited() throws {
		let gate = try fixture.open(fixture.paths.activationGate), other = try fixture.open(fixture.paths.singletonLock)
		defer { Darwin.close(gate); Darwin.close(other) }
		XCTAssertEqual(ergoptiFlock(gate, LOCK_EX | LOCK_NB), 0)
		let probed = DispatchSemaphore(value: 0), answered = DispatchSemaphore(value: 0)
		let answer = ManagedLocked<Bool?>(nil), waits = ManagedLocked<Int>(0)
		let late = guardian(probed: { probed.signal() }, contended: { waits.change { $0 += 1 } })
		DispatchQueue.global(qos: .userInitiated).async {
			let started = late.processRecordsOnceForTesting()
			answer.change { $0 = started }
			answered.signal()
		}
		XCTAssertEqual(probed.wait(timeout: .now() + 10), .success)
		// The late one now waits for the gate; its first look may not have let the lock go yet.
		LeaseGuardianFixture.until("the other holds the lock") { ergoptiFlock(other, LOCK_EX | LOCK_NB) == 0 }
		XCTAssertEqual(ergoptiFlock(gate, LOCK_UN), 0)
		let result = answered.wait(timeout: .now() + 10)
		// Lets a guardian that would wait for ever end with the test.
		XCTAssertEqual(ergoptiFlock(other, LOCK_UN), 0)
		XCTAssertEqual(result, .success)
		XCTAssertEqual(answer.value, false)
		XCTAssertEqual(waits.value, 0, "it does not wait for a guardian at work")
	}

	func testASessionThatGaveEverythingBackCanBeArmedAgain() throws {
		try fixture.startGuardian()
		defer { fixture.stopGuardian() }
		let session = fixture.registration()
		for round in 1...2 {
			let answered = fixture.acknowledgeWhenPublished { [generation = fixture.generation] in $0.acknowledgement(guardianGeneration: generation) }
			XCTAssertTrue(session.arm(), "round \(round)")
			XCTAssertEqual(answered.wait(timeout: .now() + 10), .success)
			// It ends in the middle of a live write.
			XCTAssertTrue(session.beginLiveTransport(), "round \(round)")
			XCTAssertFalse(fixture.gateIsFree)
			session.retireAfterFence()
			XCTAssertTrue(fixture.gateIsFree)
			XCTAssertEqual(fixture.records, [])
			XCTAssertEqual(fixture.acknowledgements, [])
		}
	}

	func testASessionAnsweredInTimeIsNotNamedAsAFailure() throws {
		try skipWithoutALog()
		let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
		let owner = try fixture.own(fixture.record(token, state: .live))
		let running = guardian()
		XCTAssertTrue(running.processRecordsOnceForTesting())
		XCTAssertNotNil(fixture.acknowledgement(token))
		XCTAssertEqual(lines("durable ARMED acknowledgement failed token=" + token), 0)
		Darwin.close(owner)
		LeaseGuardianFixture.until("revoked") { self.lines("exact token fenced twice token=" + token) == 1 }
	}

	func testTwoGuardiansThatStopWithinASecondEachSaySo() throws {
		try skipWithoutALog()
		let stopped = "test termination requested; fencing every published exact token", fenced = "all published exact tokens fenced before exit"
		let before = (lines(stopped), lines(fenced))
		for _ in 1...2 {
			let ended = DispatchSemaphore(value: 0)
			do {
				let running = guardian(ended: ended)
				XCTAssertTrue(running.processRecordsOnceForTesting())
				running.terminateForTesting()
				XCTAssertEqual(ended.wait(timeout: .now() + 10), .success)
			}
			fixture.waitForNoGuardian()
		}
		XCTAssertEqual(lines(stopped) - before.0, 2)
		XCTAssertEqual(lines(fenced) - before.1, 0, "there was nothing to revoke")
		XCTAssertEqual(fences.calls, [])
	}
}
