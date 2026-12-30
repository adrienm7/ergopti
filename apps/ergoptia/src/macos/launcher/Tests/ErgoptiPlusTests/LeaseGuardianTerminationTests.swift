// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianTerminationTests.swift

// ==============================================================================
// MODULE: Lease Guardian Termination Tests
// DESCRIPTION:
// A guardian that stops revokes every session it could answer for, and only then
// leaves: it first waits for the write in progress, says that it is stopping, and
// never looks alive while it cannot order its last revocations.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianTerminationTests: XCTestCase {
	private var fixture: LeaseGuardianFixture!
	private let fences = RecordedFences()
	private let lock = NSLock()
	private var statuses: [Int32] = []
	private var owners: [Int32] = []

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws {
		owners.forEach { Darwin.close($0) }
		try fixture.removeOnceIdle()
	}
	private var ended: [Int32] { lock.lock(); defer { lock.unlock() }; return statuses }

	private func guardian(locker: @escaping (Int32) -> LeaseGuardianGateLockResult = lockGuardianActivationGate,
		sleep: @escaping (useconds_t) -> Void = { _ in }, uptime: @escaping () -> TimeInterval = { 0 },
		contention: @escaping () -> Void = {}) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/bin/ls", ownedCLIPath: "/bin/sh",
			terminateProcess: { status in self.lock.lock(); self.statuses.append(status); self.lock.unlock() }, activationGateLocker: locker,
			activationGateRetrySleep: sleep, terminationUptime: uptime, singletonContentionObserved: contention, generation: fixture.generation)
	}
	private var state: LeaseGuardianSingletonRecord? {
		FileManager.default.contents(atPath: fixture.paths.singletonLock).flatMap(LeaseGuardianSingletonRecord.parse)
	}

	func testAGuardianWithoutSessionsLeavesAtOnce() throws {
		let guardian = guardian()
		XCTAssertTrue(guardian.startObservingForTesting())
		guardian.terminateForTesting()
		LeaseGuardianFixture.until("ended") { !ended.isEmpty }
		XCTAssertEqual(ended, [LeaseWorkerExit.success.rawValue])
		XCTAssertEqual(state?.state, .draining)
		XCTAssertEqual(state?.generation, fixture.generation)
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
		XCTAssertEqual(fences.calls, [])
	}

	func testEverySessionItKnowsIsRevokedBeforeItLeaves() throws {
		let tokens = (1...3).map { String(repeating: "\($0)", count: 32) }
		owners.append(try fixture.own(fixture.record(tokens[0], runtime: .owned)))
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		// Two that appeared since: a record and an answer without its record.
		owners.append(try fixture.own(fixture.record(tokens[1])))
		try XCTUnwrap(fixture.record(tokens[2]).acknowledgement(guardianGeneration: fixture.generation))
			.write(to: URL(fileURLWithPath: fixture.paths.acknowledgementPath(token: tokens[2])))
		for folder in [fixture.paths.records + "/short.lease", fixture.paths.acknowledgements + "/short.armed", fixture.paths.records + "/notes"] {
			try Data().write(to: URL(fileURLWithPath: folder))
		}
		guardian.terminateForTesting()
		guardian.terminateForTesting()
		LeaseGuardianFixture.until("ended") { !ended.isEmpty }
		func endpoints(_ token: String) -> [String] { fences.calls.filter { $0.payload == fixture.fence(token) }.map(\.endpoint) }
		XCTAssertEqual(endpoints(tokens[0]), ["/bin/sh", "/bin/sh"])
		XCTAssertEqual(endpoints(tokens[1]), ["/bin/ls", "/bin/ls"])
		XCTAssertEqual(endpoints(tokens[2]), ["/bin/ls", "/bin/ls", "/bin/sh", "/bin/sh"])
		XCTAssertEqual(fences.calls.count, 8)
		XCTAssertEqual(ended, [LeaseWorkerExit.success.rawValue], "it leaves once")
		XCTAssertEqual(fences.calls.first { $0.payload == fixture.fence(tokens[0]) }?.closed.count, 3, "its lock, its gate and the record")
		XCTAssertEqual(fences.calls.first { $0.payload == fixture.fence(tokens[1]) }?.closed.count, 2)
	}

	func testItWaitsForTheWriteInProgress() throws {
		let guardian = guardian()
		XCTAssertTrue(guardian.startObservingForTesting())
		let registration = fixture.registration()
		XCTAssertTrue(registration.arm())
		guardian.terminateForTesting()
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		XCTAssertEqual(state?.state, .active)
		XCTAssertEqual(ended, [])
		XCTAssertEqual(fences.calls, [])
		XCTAssertTrue(registration.beginLiveTransport(), "the write that was allowed goes through")
		registration.endLiveTransport()
		LeaseGuardianFixture.until("ended") { !ended.isEmpty }
		XCTAssertEqual(state?.state, .draining)
		XCTAssertFalse(registration.beginLiveTransport())
		XCTAssertEqual(fences.calls.map(\.payload), [fixture.fence(), fixture.fence()])
		registration.retireAfterFence()
	}

	func testABrokenGateIsRetriedWhileSessionsAreRevoked() throws {
		var failures = 0, pauses: [useconds_t] = [], clock: TimeInterval = 100, healthy: [Bool] = [], fenced: [Int] = []
		owners.append(try fixture.own(fixture.record()))
		let paths = fixture.paths
		let guardian = guardian(locker: { gate in
			failures += 1
			healthy.append(legacyGuardianIsHealthy(paths))
			fenced.append(self.fences.calls.count)
			switch failures {
			case 1: return .failed(EINTR)
			case 2...7: clock += 0.5; return .failed(EBADF)
			default: return lockGuardianActivationGate(gate)
			}
		}, sleep: { pauses.append($0) }, uptime: { clock })
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		guardian.terminateForTesting()
		LeaseGuardianFixture.until("ended") { !ended.isEmpty }
		XCTAssertEqual(healthy, [true, true] + Array(repeating: false, count: 6), "an interruption is no failure; a failure stops looking alive")
		let quick = LauncherTimings.guardianArmPoll.microseconds
		XCTAssertEqual(pauses, [quick, quick, 100_000, 100_000, 100_000, 100_000])
		XCTAssertEqual(fenced, [0, 0, 0, 0, 2, 2, 4, 4], "at the third failure, then once a second")
		XCTAssertEqual(fences.calls.count, 6)
		XCTAssertEqual(state?.state, .draining)
	}

	func testASharedProbeDelaysTheStartWithoutRefusingIt() throws {
		let probe = try fixture.open(fixture.paths.singletonLock)
		XCTAssertEqual(ergoptiFlock(probe, LOCK_SH | LOCK_NB), 0)
		var waits = 0
		let guardian = guardian(contention: { waits += 1; if waits == 3 { Darwin.close(probe) } })
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		XCTAssertEqual(waits, 3)
		XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths))
	}

	func testALossOfTheRecordsFolderStopsIt() throws {
		let guardian = guardian()
		XCTAssertTrue(guardian.startObservingForTesting())
		try FileManager.default.moveItem(atPath: fixture.paths.records, toPath: fixture.home.path + "/moved")
		LeaseGuardianFixture.until("ended") { !ended.isEmpty }
		XCTAssertEqual(state?.state, .draining)
	}

	func testARecordReplacedUnderItsWatchStopsIt() throws {
		owners.append(try fixture.own(fixture.record()))
		let guardian = guardian()
		XCTAssertTrue(guardian.startObservingForTesting())
		try XCTUnwrap(fixture.record().encoded).write(to: URL(fileURLWithPath: fixture.paths.recordPath(token: fixture.token)), options: .atomic)
		LeaseGuardianFixture.until("ended") { !ended.isEmpty }
		XCTAssertEqual(fences.calls.map(\.payload), [fixture.fence(), fixture.fence()])
	}

	func testAFolderOrALockItCannotTrustKeepsItFromStarting() throws {
		let real = fixture.home.path + "/elsewhere"
		XCTAssertTrue(FileManager.default.createFile(atPath: real, contents: nil))
		XCTAssertEqual(symlink(real, fixture.paths.singletonLock), 0)
		XCTAssertFalse(guardian().processRecordsOnceForTesting(), "its lock is a link")
		XCTAssertEqual(unlink(fixture.paths.singletonLock), 0)
		XCTAssertEqual(symlink(real, fixture.paths.activationGate), 0)
		XCTAssertFalse(guardian().processRecordsOnceForTesting(), "its gate is a link")
		XCTAssertEqual(unlink(fixture.paths.activationGate), 0)
		XCTAssertEqual(rmdir(fixture.paths.acknowledgements), 0)
		XCTAssertEqual(symlink(fixture.home.path, fixture.paths.acknowledgements), 0)
		XCTAssertFalse(guardian().processRecordsOnceForTesting(), "a folder is a link")
		XCTAssertFalse(guardian().startObservingForTesting())
	}
}
