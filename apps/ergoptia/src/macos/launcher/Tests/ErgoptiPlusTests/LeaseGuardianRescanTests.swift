// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianRescanTests.swift

// ==============================================================================
// MODULE: Lease Guardian Rescan Tests
// DESCRIPTION:
// What a guardian at work does when its folder changes under it: it watches each
// session once, never revokes one that is still held, answers a session that
// comes back, keeps a newer answer, and stops as soon as it cannot see its
// records any more.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// A revocation that does not return until the test lets it.
private final class HeldFences: LeaseCLIExecuting, LeaseCLIExecutingWithDescriptorClosure {
	private let lock = NSLock()
	private let gate = DispatchSemaphore(value: 0)
	private var payloads: [String] = []
	private var held = true
	var calls: [String] { lock.lock(); defer { lock.unlock() }; return payloads }
	func execute(cliPath: String, payload: String, timeout: TimeInterval, interruption: () -> LeaseCLIInterruption) -> LeaseCLIResult {
		lock.lock(); payloads.append(payload); let wait = held; lock.unlock()
		if wait { gate.wait(); gate.signal() }
		return .success
	}
	func execute(cliPath: String, payload: String, timeout: TimeInterval, interruption: () -> LeaseCLIInterruption,
		closingDescriptors: [Int32]) -> LeaseCLIResult {
		execute(cliPath: cliPath, payload: payload, timeout: timeout, interruption: interruption)
	}
	func release() {
		lock.lock(); held = false; lock.unlock()
		gate.signal()
	}
}

final class LeaseGuardianRescanTests: XCTestCase {
	private let second = String(repeating: "2", count: 32)
	private let other = "abcdef1234567890abcdef1234567890"
	private var fixture: LeaseGuardianFixture!
	private var fences = RecordedFences()
	private var owners: [Int32] = []
	private let lock = NSLock()
	private var statuses: [Int32] = []
	private var answers: [String] = []

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws {
		owners.forEach { Darwin.close($0) }
		_ = chmod(fixture.paths.records, 0o700)
		try fixture.removeOnceIdle()
	}

	private var ended: [Int32] { lock.lock(); defer { lock.unlock() }; return statuses }
	private var answered: [String] { lock.lock(); defer { lock.unlock() }; return answers }
	private func guardian(executor: LeaseCLIExecuting? = nil,
		locker: @escaping (Int32) -> LeaseGuardianGateLockResult = lockGuardianActivationGate) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: executor ?? fences, cliPath: "/bin/ls", ownedCLIPath: "/bin/sh",
			acknowledgementWriter: { data, path, directory in
				self.lock.lock(); self.answers.append(path); self.lock.unlock()
				return writeGuardianFileAtomically(data: data, path: path, directory: directory)
			},
			terminateProcess: { status in self.lock.lock(); self.statuses.append(status); self.lock.unlock() },
			activationGateLocker: locker, generation: fixture.generation)
	}
	@discardableResult
	private func own(_ record: LeaseGuardianRecord) throws -> Int32 {
		let owner = try fixture.own(record)
		owners.append(owner)
		return owner
	}
	private func end(_ owner: Int32) { owners.removeAll { $0 == owner }; Darwin.close(owner) }
	private func settle() { usleep(LauncherTimings.testGuardianSettle.microseconds) }
	/// Changes the records folder, which makes a watching guardian look again.
	private func touchRecords(_ name: String = "note") throws {
		try Data().write(to: URL(fileURLWithPath: fixture.paths.records + "/" + name))
	}
	private func revocations(_ token: String? = nil) -> Int {
		fences.calls.filter { $0.payload == fixture.fence(token) }.count
	}
	private func put(_ data: Data, at path: String, atomically: Bool = false) throws {
		try data.write(to: URL(fileURLWithPath: path), options: atomically ? .atomic : [])
	}

	func testEachSessionIsWatchedOnceHoweverOftenTheFolderChanges() throws {
		let first = try own(fixture.record())
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		// Created empty under another name, then moved in: a session appears whole.
		let staged = fixture.home.path + "/staged"
		try put(try XCTUnwrap(fixture.record(second).encoded), at: staged)
		owners.append(try fixture.open(staged))
		XCTAssertEqual(ergoptiFlock(owners.last ?? -1, LOCK_EX | LOCK_NB), 0)
		XCTAssertEqual(rename(staged, fixture.paths.recordPath(token: second)), 0)
		LeaseGuardianFixture.until("the second session is answered") { self.fixture.acknowledgement(self.second) != nil }
		XCTAssertEqual(answered.filter { $0.contains(fixture.token) }.count, 1)
		end(first)
		LeaseGuardianFixture.until("the first is cleaned") {
			!FileManager.default.fileExists(atPath: self.fixture.paths.recordPath(token: self.fixture.token))
				&& self.fixture.acknowledgement() == nil
		}
		XCTAssertEqual(revocations(), 2)
		XCTAssertEqual(ended, [])
	}

	func testASessionThatComesBackIsAnsweredAgain() throws {
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		for round in 1...2 {
			let registration = fixture.registration()
			XCTAssertTrue(registration.arm(), "round \(round)")
			registration.retireAfterFence()
			LeaseGuardianFixture.until("cleaned \(round)") { self.fixture.records.isEmpty && self.fixture.acknowledgements.isEmpty }
			settle()
		}
		XCTAssertEqual(fences.calls, [])
	}

	/// An owner that says it retired but still holds its record is not revoked behind its back.
	func testASessionStillHeldIsNotRevokedForItsAnswer() throws {
		let owner = try own(fixture.record())
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		XCTAssertNotNil(fixture.acknowledgement())
		XCTAssertTrue(replaceGuardianData(try XCTUnwrap(fixture.record(state: .retired).encoded), descriptor: owner))
		try touchRecords()
		settle()
		XCTAssertEqual(fences.calls, [])
		XCTAssertNotNil(fixture.acknowledgement())
		XCTAssertEqual(ended, [])
	}

	func testAnOwnerThatRetiresAndRemovesItsRecordDoesNotStopTheGuardian() throws {
		let owner = try own(fixture.record())
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		XCTAssertTrue(replaceGuardianData(try XCTUnwrap(fixture.record(state: .retired).encoded), descriptor: owner))
		XCTAssertEqual(unlink(fixture.paths.recordPath(token: fixture.token)), 0)
		try touchRecords()
		settle()
		XCTAssertEqual(ended, [])
		XCTAssertEqual(fences.calls, [])
		XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths))
		end(owner)
		LeaseGuardianFixture.until("its answer goes with it") { self.fixture.acknowledgement() == nil }
		XCTAssertEqual(fences.calls, [])
	}

	func testALeftAnswerIsRevokedByOneRecoveryAtATimeAndAgainWhenItReturns() throws {
		let held = HeldFences()
		defer { held.release() }
		let answer = try XCTUnwrap(fixture.record().acknowledgement(guardianGeneration: other))
		let path = fixture.paths.acknowledgementPath(token: fixture.token)
		try put(answer, at: path)
		let running = guardian(executor: held)
		XCTAssertTrue(running.startObservingForTesting())
		LeaseGuardianFixture.until("the recovery has started") { !held.calls.isEmpty }
		let started = held.calls.count
		try touchRecords()
		settle()
		XCTAssertEqual(held.calls.count, started, "no second recovery of the same answer")
		held.release()
		LeaseGuardianFixture.until("the answer is removed") { !FileManager.default.fileExists(atPath: path) }
		settle()
		let finished = held.calls.count
		try put(answer, at: path)
		try touchRecords("another")
		LeaseGuardianFixture.until("revoked again") { held.calls.count > finished }
		LeaseGuardianFixture.until("removed again") { !FileManager.default.fileExists(atPath: path) }
	}

	func testAnAnswerWrittenAnewDuringItsRecoveryIsKept() throws {
		let held = HeldFences()
		defer { held.release() }
		let answer = try XCTUnwrap(fixture.record().acknowledgement(guardianGeneration: other))
		let path = fixture.paths.acknowledgementPath(token: fixture.token)
		try put(answer, at: path)
		let running = guardian(executor: held)
		XCTAssertTrue(running.processRecordsOnceForTesting())
		LeaseGuardianFixture.until("the recovery has started") { !held.calls.isEmpty }
		try put(answer, at: path, atomically: true)
		held.release()
		LeaseGuardianFixture.until("both revocations are sent") { held.calls.count == 4 }
		settle()
		XCTAssertEqual(FileManager.default.contents(atPath: path), answer, "another file, even with the same words")
	}

	func testARetiringSessionKeepsTheAnswerOfANewerGuardian() throws {
		try fixture.startGuardian()
		let registration = fixture.registration()
		let done = fixture.acknowledgeWhenPublished { [generation = fixture.generation] in $0.acknowledgement(guardianGeneration: generation) }
		XCTAssertTrue(registration.arm())
		done.wait()
		let path = fixture.paths.acknowledgementPath(token: fixture.token)
		let written = try XCTUnwrap(FileManager.default.contents(atPath: path))
		let newer = Data(String(decoding: written, as: UTF8.self).replacingOccurrences(of: fixture.generation, with: other).utf8)
		try put(newer, at: path, atomically: true)
		registration.retireAfterFence()
		XCTAssertEqual(FileManager.default.contents(atPath: path), newer)
		XCTAssertEqual(fixture.records, [])
	}

	func testEndingNoWriteKeepsTheGuardianWaiting() throws {
		try fixture.startGuardian()
		let registration = fixture.registration()
		XCTAssertEqual(registration.childCloseDescriptors, [], "an unarmed session holds nothing")
		let done = fixture.acknowledgeWhenPublished { [generation = fixture.generation] in $0.acknowledgement(guardianGeneration: generation) }
		XCTAssertTrue(registration.arm())
		done.wait()
		registration.endLiveTransport()
		XCTAssertFalse(fixture.gateIsFree, "the first live write is still to come")
		registration.cancelBeforeActivation()
	}

	func testASessionThatAppearsWhileTheGuardianStopsIsRevokedToo() throws {
		owners.append(try fixture.own(fixture.record()))
		let late = fixture.record(second), path = fixture.paths.recordPath(token: second)
		let text = try XCTUnwrap(late.encoded)
		let running = guardian(locker: { gate in
			FileManager.default.createFile(atPath: path, contents: text)
			return lockGuardianActivationGate(gate)
		})
		XCTAssertTrue(running.processRecordsOnceForTesting())
		running.terminateForTesting()
		LeaseGuardianFixture.until("ended") { !self.ended.isEmpty }
		XCTAssertEqual(revocations(second), 2)
		XCTAssertEqual(revocations(), 2)
	}

	/// A record under a token's name that speaks of another token chooses no runtime for it.
	func testAForeignRecordChoosesNoRuntimeForAStoppingGuardian() throws {
		let running = guardian()
		XCTAssertTrue(running.processRecordsOnceForTesting())
		let foreign = LeaseGuardianRecord(token: second, nonce: fixture.nonce, ownerPID: 1, state: .live, runtime: .owned)
		try put(try XCTUnwrap(foreign.encoded), at: fixture.paths.recordPath(token: fixture.token))
		let files = steadyOpenFileCount()
		running.terminateForTesting()
		LeaseGuardianFixture.until("ended") { !self.ended.isEmpty }
		XCTAssertEqual(fences.calls.map(\.endpoint), ["/bin/ls", "/bin/ls", "/bin/sh", "/bin/sh"])
		assertOpenFiles(comeBackTo: files, "the record it read is closed")
	}

	func testAStoppingGuardianLetsItsRecordsFolderGo() throws {
		owners.append(try fixture.own(fixture.record()))
		let files = steadyOpenFileCount()
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		running.terminateForTesting()
		LeaseGuardianFixture.until("ended") { !self.ended.isEmpty }
		XCTAssertEqual(fences.calls.map(\.closed.count), [3, 3], "its lock, its gate and the record")
		LeaseGuardianFixture.until("its lock, its gate and the record only") { openFileCount() == files + 3 }
	}

	func testAParentFolderReplacedUnderTheGuardianStopsIt() throws {
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		let moved = fixture.home.path + "/moved"
		try FileManager.default.moveItem(atPath: fixture.paths.root, toPath: moved)
		try FileManager.default.createDirectory(atPath: fixture.paths.records, withIntermediateDirectories: true)
		// The watched folder itself only changes inside: the guardian must see that the path names another one.
		try Data().write(to: URL(fileURLWithPath: moved + "/records/note"))
		LeaseGuardianFixture.until("ended") { !self.ended.isEmpty }
		XCTAssertEqual(ended, [LeaseWorkerExit.success.rawValue])
	}

	func testARecordsFolderThatCannotBeListedStopsIt() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		XCTAssertEqual(chmod(fixture.paths.records, 0o300), 0)
		try touchRecords()
		LeaseGuardianFixture.until("ended") { !self.ended.isEmpty }
		XCTAssertEqual(ended, [LeaseWorkerExit.success.rawValue])
	}

	/// An answer changes no record: only the guardian's own round of the folders can find it.
	func testAnAnswerLeftWhileTheGuardianWorksIsFoundByItsRound() throws {
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		let path = fixture.paths.acknowledgementPath(token: fixture.token)
		try put(try XCTUnwrap(fixture.record().acknowledgement(guardianGeneration: other)), at: path)
		let deadline = Date(timeIntervalSinceNow: 25)
		while FileManager.default.fileExists(atPath: path) && Date() < deadline { settle() }
		XCTAssertFalse(FileManager.default.fileExists(atPath: path))
		XCTAssertEqual(revocations(), 4)
	}
}
