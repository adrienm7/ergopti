// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianWatchTests.swift

// ==============================================================================
// MODULE: Lease Guardian Watch Tests
// DESCRIPTION:
// What the guardian does with each file it finds: it acknowledges a session that
// is alive, revokes one whose owner is gone, and touches nothing it does not
// know. The locks and files are real; the revocations are only recorded.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianWatchTests: XCTestCase {
	private let other = "ffffffffffffffffffffffffffffffff"
	private var fixture: LeaseGuardianFixture!
	private var fences = RecordedFences()
	private var owners: [Int32] = []

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws {
		owners.forEach { Darwin.close($0) }
		try fixture.removeOnceIdle()
	}

	private func guardian(ownedCLI: String = "/absent/owned", sharedCLI: String = "/absent/shared", cap: Int = 64,
		writer: LeaseGuardianAcknowledgementWriting? = nil) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: sharedCLI, ownedCLIPath: ownedCLI,
			acknowledgementWriter: writer ?? { writeGuardianFileAtomically(data: $0, path: $1, directory: $2) },
			maximumUnacknowledgedRecords: cap, terminateProcess: { XCTFail("the guardian asked to stop with \($0)") },
			generation: fixture.generation)
	}
	@discardableResult
	private func own(_ record: LeaseGuardianRecord) throws -> Int32 {
		let owner = try fixture.own(record)
		owners.append(owner)
		return owner
	}
	private func end(_ owner: Int32) { owners.removeAll { $0 == owner }; Darwin.close(owner) }
	private func write(_ text: String, token: String) throws {
		try Data(text.utf8).write(to: URL(fileURLWithPath: fixture.paths.recordPath(token: token)))
	}
	private func endpoints(_ token: String? = nil) -> [String] {
		fences.calls.filter { $0.payload == fixture.fence(token) }.map(\.endpoint)
	}

	func testAStartedGuardianShowsItsGenerationAndItsGate() throws {
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		let state = try XCTUnwrap(FileManager.default.contents(atPath: fixture.paths.singletonLock).flatMap(LeaseGuardianSingletonRecord.parse))
		var gate = stat(), lock = stat()
		XCTAssertEqual(lstat(fixture.paths.activationGate, &gate), 0)
		XCTAssertEqual(state, LeaseGuardianSingletonRecord(generation: fixture.generation, state: .active,
			activationDevice: Int64(gate.st_dev), activationInode: UInt64(gate.st_ino)))
		XCTAssertEqual(lstat(fixture.paths.singletonLock, &lock), 0)
		XCTAssertEqual([lock.st_mode & 0o777, gate.st_mode & 0o777], [0o600, 0o600])
		XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths))
		XCTAssertFalse(self.guardian().processRecordsOnceForTesting(), "a second guardian does not start")
		XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths), "nor disturb the first")
	}

	func testAGuardianThatEndsReleasesEverything() throws {
		let filesBefore = steadyOpenFileCount()
		var guardian: RemapLeaseGuardianRuntime? = guardian()
		XCTAssertEqual(guardian?.startObservingForTesting(), true)
		guardian = nil
		LeaseGuardianFixture.until("every file is closed") { openFileCount() == filesBefore }
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
		fixture.waitForNoGuardian()
		XCTAssertTrue(self.guardian().processRecordsOnceForTesting(), "the next one starts")
	}

	func testALivingSessionIsAcknowledgedAndLeftAlone() throws {
		let owner = try own(fixture.record())
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		XCTAssertEqual(fixture.acknowledgement(), fixture.record().acknowledgement(guardianGeneration: fixture.generation))
		XCTAssertEqual(fixture.acknowledgements, [fixture.token + ".armed"])
		XCTAssertEqual(fences.calls, [])

		end(owner)
		LeaseGuardianFixture.until("the abandoned session is cleaned") { fixture.records.isEmpty && fixture.acknowledgements.isEmpty }
		XCTAssertEqual(endpoints(), ["/absent/shared", "/absent/shared"], "revoked twice through its own runtime")
		XCTAssertEqual(fences.calls.count, 2)
	}

	func testARevocationNeverInheritsTheGuardiansFiles() throws {
		let filesBefore = steadyOpenFileCount(), owner = try own(fixture.record())
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.startObservingForTesting())
		let held = openFileCount() - filesBefore - 1
		end(owner)
		LeaseGuardianFixture.until("revoked") { fences.calls.count == 2 }
		XCTAssertEqual(held, 4, "its lock, its gate, the folder and the record")
		XCTAssertEqual(fences.calls.map(\.closed.count), [held, held])
		LeaseGuardianFixture.until("the record is closed") { openFileCount() == filesBefore + 3 }
	}

	func testASessionOfTheOwnedRuntimeIsRevokedThere() throws {
		end(try own(fixture.record(runtime: .owned)))
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		LeaseGuardianFixture.until("cleaned") { fixture.records.isEmpty }
		XCTAssertEqual(endpoints(), ["/absent/owned", "/absent/owned"])
		XCTAssertNil(fixture.acknowledgement(), "a dead session is never acknowledged")
	}

	func testAnUnreadableRecordIsRevokedWhereverARuntimeIsInstalled() throws {
		for (text, name) in [("", "empty"), ("ERGOPTI_REMAP_LEASE_V2\n", "cut"),
							 (String(decoding: try XCTUnwrap(fixture.record(other).encoded), as: UTF8.self), "of another token")] {
			fences = RecordedFences()
			try write(text, token: fixture.token)
			fixture.waitForNoGuardian()
			let guardian = guardian(ownedCLI: "/bin/sh", sharedCLI: "/bin/ls")
			XCTAssertTrue(guardian.processRecordsOnceForTesting(), name)
			LeaseGuardianFixture.until(name) { fixture.records.isEmpty }
			if name != "of another token" { XCTAssertEqual(endpoints(), ["/bin/ls", "/bin/ls", "/bin/sh", "/bin/sh"], name) }
			XCTAssertEqual(endpoints(other), [], "the name of the file decides, not its text")
		}
		fences = RecordedFences()
		try write("", token: fixture.token)
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		LeaseGuardianFixture.until("nothing installed") { fixture.records.isEmpty }
		XCTAssertEqual(endpoints(), ["/absent/shared", "/absent/shared"])
	}

	func testARetiredRecordIsRevokedUnlessItsOwnWatchSawItRetire() throws {
		end(try own(fixture.record(state: .retired)))
		let first = guardian()
		XCTAssertTrue(first.processRecordsOnceForTesting())
		LeaseGuardianFixture.until("found retired") { fixture.records.isEmpty }
		XCTAssertEqual(endpoints().count, 2, "nothing proves that it was revoked")
	}

	func testASessionThatRetiresIsNotRevoked() throws {
		let owner = try own(fixture.record())
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		XCTAssertTrue(replaceGuardianData(try XCTUnwrap(fixture.record(state: .retired).encoded), descriptor: owner))
		end(owner)
		LeaseGuardianFixture.until("cleaned") { fixture.records.isEmpty && fixture.acknowledgements.isEmpty }
		XCTAssertEqual(fences.calls, [])
	}

	func testARetirementWrittenByAnyoneElseIsRevoked() throws {
		let record = fixture.record()
		let others = [
			LeaseGuardianRecord(token: record.token, nonce: other, ownerPID: record.ownerPID, state: .retired),
			LeaseGuardianRecord(token: record.token, nonce: record.nonce, ownerPID: record.ownerPID + 1, state: .retired),
			LeaseGuardianRecord(token: other, nonce: record.nonce, ownerPID: record.ownerPID, state: .retired),
			record,
		]
		for (index, retirement) in others.enumerated() {
			fences = RecordedFences()
			let owner = try own(record)
			fixture.waitForNoGuardian()
			let guardian = guardian()
			XCTAssertTrue(guardian.processRecordsOnceForTesting())
			XCTAssertTrue(replaceGuardianData(try XCTUnwrap(retirement.encoded), descriptor: owner))
			end(owner)
			LeaseGuardianFixture.until("retirement \(index)") { fixture.records.isEmpty }
			XCTAssertEqual(endpoints().count, 2, "retirement \(index)")
		}
	}

	func testFilesThatAreNotRecordsAreIgnored() throws {
		for name in ["notes.txt", "short.lease", fixture.token + ".lease.tmp", "G" + String(fixture.token.dropFirst()) + ".lease"] {
			try Data("x".utf8).write(to: URL(fileURLWithPath: fixture.paths.records + "/" + name))
		}
		try Data("x".utf8).write(to: URL(fileURLWithPath: fixture.paths.acknowledgements + "/short.armed"))
		let before = fixture.records
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		XCTAssertEqual(fixture.records, before)
		XCTAssertEqual(fences.calls, [])
	}

	func testARecordReachedThroughALinkIsIgnored() throws {
		let real = fixture.home.path + "/elsewhere"
		try XCTUnwrap(fixture.record().encoded).write(to: URL(fileURLWithPath: real))
		XCTAssertEqual(symlink(real, fixture.paths.recordPath(token: fixture.token)), 0)
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		XCTAssertEqual(fixture.records.count, 1)
		XCTAssertEqual(fences.calls, [])
	}

	func testAnAnswerThatCannotBeWrittenLeavesTheSessionUnarmed() throws {
		try own(fixture.record())
		var asked: [[String]] = []
		fixture.waitForNoGuardian()
		let guardian = guardian(writer: { asked.append([String(decoding: $0, as: UTF8.self), $1, $2]); return false })
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		let text = String(decoding: try XCTUnwrap(fixture.record().acknowledgement(guardianGeneration: fixture.generation)), as: UTF8.self)
		XCTAssertEqual(asked, [[text, fixture.paths.acknowledgementPath(token: fixture.token), fixture.paths.acknowledgements]])
		XCTAssertNil(fixture.acknowledgement())
	}

	func testUnansweredSessionsAreCountedButAnsweredOnesAreNot() throws {
		let tokens = (0..<4).map { String(repeating: "\($0)", count: 32) }
		for token in tokens { try own(fixture.record(token)) }
		// The third was answered by the guardian before this one: it comes first and never counts against the limit.
		try XCTUnwrap(fixture.record(tokens[2]).acknowledgement(guardianGeneration: other))
			.write(to: URL(fileURLWithPath: fixture.paths.acknowledgementPath(token: tokens[2])))
		var asked: [String] = []
		func names(_ cap: Int, answers: Bool) -> [Int] {
			asked = []
			fixture.waitForNoGuardian()
			let guardian = guardian(cap: cap, writer: { asked.append($1); return answers && writeGuardianFileAtomically(data: $0, path: $1, directory: $2) })
			XCTAssertTrue(guardian.processRecordsOnceForTesting())
			return asked.compactMap { path in tokens.firstIndex { path.hasSuffix($0 + ".armed") } }
		}
		XCTAssertEqual(names(2, answers: false), [2, 0], "the prior one is watched too, and counts once unanswered")
		XCTAssertEqual(names(0, answers: false), [2])
		XCTAssertEqual(names(-3, answers: false), [2])
		XCTAssertEqual(names(1, answers: true), [2, 0, 1, 3], "an answered session frees its place")
	}

	func testAnAnswerWithoutItsSessionIsRevokedThenRemoved() throws {
		let record = fixture.record(), path = URL(fileURLWithPath: fixture.paths.acknowledgementPath(token: fixture.token))
		let left = try XCTUnwrap(record.acknowledgement(guardianGeneration: other))
		try left.write(to: path)
		fixture.waitForNoGuardian()
		let guardian = guardian(ownedCLI: "/bin/sh", sharedCLI: "/bin/ls")
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		LeaseGuardianFixture.until("removed") { fixture.acknowledgements.isEmpty }
		XCTAssertEqual(endpoints(), ["/bin/ls", "/bin/ls", "/bin/sh", "/bin/sh"])
	}

	func testAnAnswerReplacedMeanwhileIsKept() throws {
		let path = URL(fileURLWithPath: fixture.paths.acknowledgementPath(token: fixture.token))
		try XCTUnwrap(fixture.record().acknowledgement(guardianGeneration: other)).write(to: path)
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.processRecordsOnceForTesting())
		let newer = Data("newer".utf8)
		try newer.write(to: path, options: .atomic)
		LeaseGuardianFixture.until("revoked") { fences.calls.count == 2 }
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		XCTAssertEqual(fixture.acknowledgement(), newer)
	}

	func testANewSessionIsSeenAsSoonAsItAppears() throws {
		fixture.waitForNoGuardian()
		let guardian = guardian()
		XCTAssertTrue(guardian.startObservingForTesting())
		let registration = fixture.registration()
		XCTAssertTrue(registration.arm())
		XCTAssertTrue(registration.guardianStillPresent())
		XCTAssertTrue(registration.beginLiveTransport())
		registration.endLiveTransport()
		registration.retireAfterFence()
		LeaseGuardianFixture.until("cleaned") { fixture.records.isEmpty && fixture.acknowledgements.isEmpty }
		XCTAssertEqual(fences.calls, [])
	}
}
