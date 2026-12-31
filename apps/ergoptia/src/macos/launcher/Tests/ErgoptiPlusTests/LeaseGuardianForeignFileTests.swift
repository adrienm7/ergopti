// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianForeignFileTests.swift

// ==============================================================================
// MODULE: Lease Guardian Foreign File Tests
// DESCRIPTION:
// What the guardian refuses to take for a session or for its answer: a file under
// another suffix, a record or an answer that names someone else, a pipe where a
// file is expected. It revokes nothing for them, answers none, keeps no file of
// theirs open, and lets a real session keep its place.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianForeignFileTests: XCTestCase {
	private let other = String(repeating: "2", count: 32)
	private let good = String(repeating: "1", count: 32)
	private var fixture: LeaseGuardianFixture!
	private var fences = RecordedFences()
	private var owners: [Int32] = []
	private var answered: [String] = []

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws {
		owners.forEach { Darwin.close($0) }
		try fixture.removeOnceIdle()
	}

	private func guardian(cap: Int = 64) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/absent/shared", ownedCLIPath: "/absent/owned",
			acknowledgementWriter: { data, path, directory in
				self.answered.append(path)
				return writeGuardianFileAtomically(data: data, path: path, directory: directory)
			}, maximumUnacknowledgedRecords: cap, terminateProcess: { _ in }, generation: fixture.generation)
	}
	private func put(_ text: Data, at path: String) throws {
		try text.write(to: URL(fileURLWithPath: path))
	}
	/// Gives the guardian's background work the time to do what it must not do.
	private func settle() { usleep(LauncherTimings.testGuardianSettle.microseconds) }
	private func revocations(_ token: String? = nil) -> Int {
		fences.calls.filter { $0.payload == fixture.fence(token) }.count
	}

	func testOnlyALeaseFileNamesASession() throws {
		try put(try XCTUnwrap(fixture.record().encoded), at: fixture.paths.recordPath(token: fixture.token))
		let draft = fixture.paths.records + "/" + fixture.token + ".draft"
		try put(Data("x".utf8), at: draft)
		try put(Data("x".utf8), at: fixture.paths.records + "/short.lease")
		let running = guardian()
		XCTAssertTrue(running.processRecordsOnceForTesting())
		LeaseGuardianFixture.until("the abandoned session is cleaned") {
			!FileManager.default.fileExists(atPath: self.fixture.paths.recordPath(token: self.fixture.token))
		}
		settle()
		XCTAssertEqual(revocations(), 2, "one session, however many files carry its token")
		XCTAssertEqual(fences.calls.count, 2, "a name that is no token names no session")
		XCTAssertEqual(fixture.records, [fixture.token + ".draft", "short.lease"].sorted())
	}

	func testAStoppingGuardianRevokesNothingForAStrayFile() throws {
		try put(Data("x".utf8), at: fixture.paths.records + "/" + fixture.token + ".draft")
		try put(Data("x".utf8), at: fixture.paths.acknowledgements + "/" + other + ".draft")
		var ended: [Int32] = []
		let lock = NSLock()
		let running = RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences,
			terminateProcess: { status in lock.lock(); ended.append(status); lock.unlock() }, generation: fixture.generation)
		XCTAssertTrue(running.processRecordsOnceForTesting())
		running.terminateForTesting()
		LeaseGuardianFixture.until("ended") { lock.lock(); defer { lock.unlock() }; return !ended.isEmpty }
		XCTAssertEqual(fences.calls, [])
	}

	func testALivingOwnerOfADamagedRecordIsNeverAnswered() throws {
		let another = LeaseGuardianRecord(token: other, nonce: fixture.nonce, ownerPID: getpid(), state: .live)
		for record in [another, fixture.record(state: .retired)] {
			answered = []
			let path = fixture.paths.recordPath(token: fixture.token)
			try put(try XCTUnwrap(record.encoded), at: path)
			let owner = try fixture.open(path)
			XCTAssertEqual(ergoptiFlock(owner, LOCK_EX | LOCK_NB), 0)
			fixture.waitForNoGuardian()
			let running = guardian()
			XCTAssertTrue(running.processRecordsOnceForTesting())
			XCTAssertEqual(answered, [], record.state.rawValue + " " + record.token)
			XCTAssertEqual(fixture.acknowledgements, [])
			Darwin.close(owner)
			LeaseGuardianFixture.until("cleaned") { self.fixture.records.isEmpty }
		}
	}

	func testAnAnswerThatNamesNothingOfItsSessionIsLeftAlone() throws {
		let record = fixture.record()
		let naming = try XCTUnwrap(fixture.record(other).acknowledgement(guardianGeneration: fixture.generation))
		let exact = String(decoding: try XCTUnwrap(record.acknowledgement(guardianGeneration: fixture.generation)), as: UTF8.self)
		let answers: [(String, Data)] = [
			("of another session", naming),
			("with a nonce that is none", Data("ARMED\n\(fixture.token)\nshort\n\(fixture.generation)\n".utf8)),
			("cut before its end", Data(String(exact.dropLast()).utf8)),
			("of one word", Data("ARMED".utf8)),
			("empty", Data())
		]
		for (name, text) in answers {
			let path = fixture.paths.acknowledgementPath(token: fixture.token)
			try put(text, at: path)
			fixture.waitForNoGuardian()
			let running = guardian()
			XCTAssertTrue(running.processRecordsOnceForTesting(), name)
			settle()
			XCTAssertEqual(fences.calls, [], name)
			XCTAssertEqual(FileManager.default.contents(atPath: path), text, name)
		}
	}

	/// A record the guardian may only read is not watched: its answer stands while the record still justifies it.
	func testAnAnswerIsRevokedOnlyWhenItsRecordNoLongerJustifiesIt() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let live = fixture.record()
		let newer = LeaseGuardianRecord(token: fixture.token, nonce: other, ownerPID: getpid(), state: .live)
		let records: [(String, Data, Bool)] = [
			("the same session", try XCTUnwrap(live.encoded), true),
			("a newer session", try XCTUnwrap(newer.encoded), false),
			("a retired one", try XCTUnwrap(fixture.record(state: .retired).encoded), false),
			("a record of another token", try XCTUnwrap(fixture.record(other).encoded), false),
			("no record at all", Data("text".utf8), false)
		]
		let path = fixture.paths.recordPath(token: fixture.token), answer = fixture.paths.acknowledgementPath(token: fixture.token)
		for (name, text, justified) in records {
			fences = RecordedFences()
			try? FileManager.default.removeItem(atPath: path)
			try put(text, at: path)
			XCTAssertEqual(chmod(path, 0o400), 0)
			try put(try XCTUnwrap(live.acknowledgement(guardianGeneration: other)), at: answer)
			fixture.waitForNoGuardian()
			let files = steadyOpenFileCount()
			let running = guardian()
			XCTAssertTrue(running.processRecordsOnceForTesting(), name)
			if justified {
				settle()
				XCTAssertEqual(fences.calls, [], name)
				XCTAssertEqual(fixture.acknowledgements, [fixture.token + ".armed"], name)
			} else {
				LeaseGuardianFixture.until(name) { self.fixture.acknowledgements.isEmpty }
				XCTAssertEqual(revocations(), fences.calls.count, name)
				XCTAssertGreaterThanOrEqual(revocations(), 2, name)
			}
			LeaseGuardianFixture.until("\(name): only its two locks stay open") { openFileCount() == files + 2 }
			XCTAssertEqual(answered, [], name)
		}
	}

	/// How many descriptors of this process are open on the file now under a path.
	private func descriptors(on path: String) -> Int {
		var named = stat()
		XCTAssertEqual(lstat(path, &named), 0)
		return (0..<1024).filter { descriptor in
			var open = stat()
			return fstat(Int32(descriptor), &open) == 0 && open.st_dev == named.st_dev && open.st_ino == named.st_ino
		}.count
	}

	func testAStaleAnswerNeverOpensAPlaceOverTheLimit() throws {
		owners.append(try fixture.own(fixture.record()))
		let stale = LeaseGuardianRecord(token: fixture.token, nonce: other, ownerPID: 1, state: .live)
		try put(try XCTUnwrap(stale.acknowledgement(guardianGeneration: other)),
			at: fixture.paths.acknowledgementPath(token: fixture.token))
		let path = fixture.paths.recordPath(token: fixture.token)
		// Counted by file, not in all: the first pass of a process opens descriptors it keeps.
		let held = descriptors(on: path)
		let running = guardian(cap: 0)
		XCTAssertTrue(running.processRecordsOnceForTesting())
		XCTAssertEqual(answered, [])
		XCTAssertEqual(descriptors(on: path), held, "a refused record is closed again")
	}

	/// A damaged record must not take the only free place from the session that follows it.
	func testADamagedRecordNeverComesBeforeARealSession() throws {
		let foreign = LeaseGuardianRecord(token: fixture.token, nonce: fixture.nonce, ownerPID: getpid(), state: .live)
		for damaged in [foreign, fixture.record(other, state: .retired)] {
			answered = []
			owners.append(try fixture.own(fixture.record(good)))
			let path = fixture.paths.recordPath(token: other)
			try put(try XCTUnwrap(damaged.encoded), at: path)
			owners.append(try fixture.open(path))
			XCTAssertEqual(ergoptiFlock(owners.last ?? -1, LOCK_EX | LOCK_NB), 0)
			try put(try XCTUnwrap(fixture.record(other).acknowledgement(guardianGeneration: fixture.generation)),
				at: fixture.paths.acknowledgementPath(token: other))
			fixture.waitForNoGuardian()
			let running = guardian(cap: 1)
			XCTAssertTrue(running.processRecordsOnceForTesting())
			XCTAssertEqual(answered, [fixture.paths.acknowledgementPath(token: good)], damaged.state.rawValue)
			owners.forEach { Darwin.close($0) }
			owners = []
			LeaseGuardianFixture.until("cleaned") { self.fixture.records.isEmpty }
		}
	}

	func testNothingIsDoneForASessionOverTheLimit() throws {
		let path = fixture.paths.recordPath(token: fixture.token)
		for text in [try XCTUnwrap(fixture.record().encoded), Data("cut".utf8)] {
			try put(text, at: path)
			fixture.waitForNoGuardian()
			let running = guardian(cap: 0)
			XCTAssertTrue(running.processRecordsOnceForTesting())
			settle()
			XCTAssertEqual(fences.calls, [])
			XCTAssertEqual(FileManager.default.contents(atPath: path), text)
		}
	}

	func testAPipeUnderARecordsNameIsClosedAgain() throws {
		XCTAssertEqual(mkfifo(fixture.paths.recordPath(token: fixture.token), 0o600), 0)
		let files = steadyOpenFileCount()
		let running = guardian()
		XCTAssertTrue(running.processRecordsOnceForTesting())
		settle()
		assertOpenFiles(comeBackTo: files + 2, "only its two locks stay open")
		XCTAssertEqual(fences.calls, [])
	}

	func testAGateThatIsNoFileKeepsTheGuardianFromStarting() throws {
		XCTAssertEqual(mkfifo(fixture.paths.activationGate, 0o600), 0)
		let files = steadyOpenFileCount()
		let running = guardian()
		XCTAssertFalse(running.processRecordsOnceForTesting())
		assertOpenFiles(comeBackTo: files + 1, "the pipe is not kept open")
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
	}

	func testALockThatIsNoFileIsNotAGuardianAtWork() throws {
		XCTAssertEqual(mkfifo(fixture.paths.singletonLock, 0o600), 0)
		XCTAssertTrue(FileManager.default.createFile(atPath: fixture.paths.activationGate, contents: nil))
		let holder = Darwin.open(fixture.paths.singletonLock, O_RDWR | O_CLOEXEC | O_NONBLOCK)
		XCTAssertGreaterThanOrEqual(holder, 0)
		defer { Darwin.close(holder) }
		_ = ergoptiFlock(holder, LOCK_EX | LOCK_NB)
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
		// A Mac refuses every lock on a pipe: left here, it would look like a guardian that never leaves.
		XCTAssertEqual(unlink(fixture.paths.singletonLock), 0)
	}

	func testNoOpenLockIsNeverAGuardianAtWork() {
		XCTAssertFalse(guardianSingletonIsExclusivelyHeld(descriptor: -1))
	}

	func testAGuardianThatNeverStartedOwnsNoStream() {
		var running: RemapLeaseGuardianRuntime? = guardian()
		XCTAssertNotNil(running)
		running = nil
		for stream in [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO] {
			XCTAssertNotEqual(fcntl(stream, F_GETFD), -1, "stream \(stream)")
		}
	}

	func testARevocationIsToldOnlyOfTheFilesTheGuardianHolds() throws {
		let owner = try fixture.own(fixture.record())
		let running = guardian()
		XCTAssertTrue(running.processRecordsOnceForTesting())
		Darwin.close(owner)
		LeaseGuardianFixture.until("revoked") { self.fences.calls.count == 2 }
		for call in fences.calls {
			XCTAssertEqual(call.closed.count, 3, "its lock, its gate and the record")
			XCTAssertEqual(call.closed.filter { $0 <= STDERR_FILENO }, [])
		}
	}
}
