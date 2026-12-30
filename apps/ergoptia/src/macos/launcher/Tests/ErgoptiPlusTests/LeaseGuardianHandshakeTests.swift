// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianHandshakeTests.swift

// ==============================================================================
// MODULE: Lease Guardian Handshake Tests
// DESCRIPTION:
// A keyboard session writes nothing to the remapper before a living guardian has
// acknowledged it. The guardian here is played by hand with real locks and real
// files: each thing it must prove is wrong in turn, and nothing is left behind.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianHandshakeTests: XCTestCase {
	private let otherGeneration = "abcdef1234567890abcdef1234567890"
	private var fixture: LeaseGuardianFixture!
	private var filesBefore = 0

	override func setUpWithError() throws {
		filesBefore = steadyOpenFileCount()
		fixture = try LeaseGuardianFixture()
		try fixture.startGuardian()
	}
	override func tearDownWithError() throws {
		try fixture.removeOnceIdle()
		assertOpenFiles(comeBackTo: filesBefore, "every file is closed again")
	}

	private func armed(authorized: @escaping () -> Bool = { true }) throws -> LeaseGuardianRegistration {
		let registration = fixture.registration(authorized: authorized)
		let answered = fixture.acknowledgeWhenPublished { [generation = fixture.generation] in $0.acknowledgement(guardianGeneration: generation) }
		XCTAssertTrue(registration.arm())
		answered.wait()
		return registration
	}
	/// A session that a guardian answering like that must never arm.
	private func assertRefused(_ name: String, line: UInt = #line, _ answer: @escaping (LeaseGuardianRecord) -> Data?) {
		let registration = fixture.registration(timeout: 0.15)
		let answered = fixture.acknowledgeWhenPublished(answer)
		XCTAssertFalse(registration.arm(), name, line: line)
		answered.wait()
		XCTAssertFalse(registration.guardianStillPresent(), name, line: line)
		XCTAssertFalse(registration.beginLiveTransport(), name, line: line)
		XCTAssertEqual(registration.childCloseDescriptors, [], name, line: line)
		XCTAssertEqual(fixture.records, [], name, line: line)
		XCTAssertTrue(fixture.gateIsFree, name, line: line)
		try? FileManager.default.removeItem(atPath: fixture.paths.acknowledgementPath(token: fixture.token))
	}

	func testASessionPublishesItsLockedRecordAndWaitsForItsAnswer() throws {
		var published: LeaseGuardianRecord?, wasLocked = false, attributes = stat()
		let path = fixture.paths.recordPath(token: fixture.token), registration = fixture.registration()
		let answered = fixture.acknowledgeWhenPublished { [generation = fixture.generation] record in
			published = record
			lstat(path, &attributes)
			let reader = Darwin.open(path, O_RDONLY | O_CLOEXEC)
			wasLocked = ergoptiFlock(reader, LOCK_SH | LOCK_NB) != 0
			Darwin.close(reader)
			return record.acknowledgement(guardianGeneration: generation)
		}
		XCTAssertTrue(registration.arm())
		answered.wait()
		let record = try XCTUnwrap(published)
		XCTAssertEqual(record, LeaseGuardianRecord(token: fixture.token, nonce: record.nonce, ownerPID: getpid(), state: .live, runtime: .owned))
		XCTAssertNotEqual(record.nonce, record.token)
		XCTAssertTrue(wasLocked)
		XCTAssertEqual(attributes.st_mode & 0o777, 0o600)
		XCTAssertEqual(fixture.records, [fixture.token + ".lease"], "no temporary name is left")
		XCTAssertEqual(registration.childCloseDescriptors.count, 3)
		XCTAssertTrue(registration.guardianStillPresent())
		XCTAssertFalse(fixture.gateIsFree, "the guardian cannot drain before the first live write")
		XCTAssertFalse(registration.arm(), "one session, one record")
		registration.cancelBeforeActivation()
		XCTAssertTrue(fixture.gateIsFree)
		XCTAssertEqual(fixture.records, [])
		XCTAssertEqual(fixture.acknowledgements, [])
		XCTAssertFalse(registration.guardianStillPresent())
	}

	func testTwoSessionsNeverShareTheirNonce() throws {
		var nonces: Set<String> = []
		for _ in 0..<2 {
			let registration = fixture.registration()
			let answered = fixture.acknowledgeWhenPublished { [generation = fixture.generation] in
				nonces.insert($0.nonce)
				return $0.acknowledgement(guardianGeneration: generation)
			}
			XCTAssertTrue(registration.arm())
			answered.wait()
			registration.retireAfterFence()
		}
		XCTAssertEqual(nonces.count, 2)
	}

	func testOnlyTheExactAnswerOfTheLivingGuardianArms() throws {
		let generation = fixture.generation, other = otherGeneration
		assertRefused("no answer") { _ in nil }
		assertRefused("another generation") { $0.acknowledgement(guardianGeneration: other) }
		assertRefused("another session of this token") {
			LeaseGuardianRecord(token: $0.token, nonce: other, ownerPID: 1, state: .live).acknowledgement(guardianGeneration: generation)
		}
		assertRefused("another token") {
			LeaseGuardianRecord(token: other, nonce: $0.nonce, ownerPID: 1, state: .live).acknowledgement(guardianGeneration: generation)
		}
		assertRefused("a longer text") { $0.acknowledgement(guardianGeneration: generation).map { $0 + Data("\n".utf8) } }
		assertRefused("another word") {
			$0.acknowledgement(guardianGeneration: generation).map { Data("armed".utf8) + $0.dropFirst(5) }
		}
	}

	func testOnlyAGuardianThatHoldsItsLockAndNamesThisGateArms() throws {
		let generation = fixture.generation
		func refuse(_ name: String, line: UInt = #line) { assertRefused(name, line: line) { $0.acknowledgement(guardianGeneration: generation) } }
		for state in [LeaseGuardianSingletonState.starting, .draining] {
			try fixture.publish(state)
			refuse(state.rawValue)
		}
		try fixture.publish(inode: 1)
		refuse("another gate")
		try fixture.publish(device: 1)
		refuse("a gate on another disk")
		XCTAssertTrue(replaceGuardianData(Data("text".utf8), descriptor: fixture.singleton))
		refuse("an unreadable state")
		try fixture.publish()
		_ = ergoptiFlock(fixture.singleton, LOCK_UN)
		refuse("a guardian that is gone")
		XCTAssertEqual(ergoptiFlock(fixture.singleton, LOCK_EX | LOCK_NB), 0)
		XCTAssertEqual(ergoptiFlock(fixture.gate, LOCK_EX | LOCK_NB), 0)
		let registration = fixture.registration(timeout: 0.15)
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: generation) }
		XCTAssertFalse(registration.arm(), "a guardian that is draining")
		answered.wait()
		_ = ergoptiFlock(fixture.gate, LOCK_UN)
		try armed().cancelBeforeActivation()
	}

	func testAGuardianReachedThroughALinkIsNotRead() throws {
		let real = fixture.home.path + "/elsewhere.lock"
		try FileManager.default.moveItem(atPath: fixture.paths.singletonLock, toPath: real)
		XCTAssertEqual(symlink(real, fixture.paths.singletonLock), 0)
		assertRefused("a link") { [generation = fixture.generation] in $0.acknowledgement(guardianGeneration: generation) }
	}

	func testAFolderThatIsNotTheUsersOwnIsRefused() throws {
		let real = fixture.home.path + "/elsewhere"
		try FileManager.default.moveItem(atPath: fixture.paths.records, toPath: real)
		XCTAssertEqual(symlink(real, fixture.paths.records), 0)
		XCTAssertFalse(fixture.registration(timeout: 0.05).arm(), "a link")
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: real), [])
		XCTAssertEqual(unlink(fixture.paths.records), 0)
		XCTAssertTrue(FileManager.default.createFile(atPath: fixture.paths.records, contents: nil))
		XCTAssertFalse(fixture.registration(timeout: 0.05).arm(), "a file")
	}

	func testTheFoldersAreClosedToEveryoneElse() throws {
		let folders = [fixture.paths.root, fixture.paths.records, fixture.paths.acknowledgements]
		for folder in folders { XCTAssertEqual(chmod(folder, 0o755), 0) }
		try armed().cancelBeforeActivation()
		for folder in folders {
			var attributes = stat()
			XCTAssertEqual(lstat(folder, &attributes), 0)
			XCTAssertEqual(attributes.st_mode & 0o777, 0o700, folder)
		}
	}

	func testALiveWriteKeepsTheGuardianFromDraining() throws {
		let registration = try armed()
		XCTAssertTrue(registration.beginLiveTransport())
		XCTAssertFalse(registration.beginLiveTransport(), "one write at a time")
		XCTAssertFalse(fixture.gateIsFree)
		registration.endLiveTransport()
		XCTAssertTrue(fixture.gateIsFree)
		registration.endLiveTransport()
		XCTAssertTrue(registration.beginLiveTransport(), "the next write takes the gate again")
		XCTAssertFalse(fixture.gateIsFree)
		registration.endLiveTransport()
		XCTAssertEqual(ergoptiFlock(fixture.gate, LOCK_EX | LOCK_NB), 0)
		XCTAssertFalse(registration.beginLiveTransport(), "the guardian drains")
		_ = ergoptiFlock(fixture.gate, LOCK_UN)
		XCTAssertTrue(registration.beginLiveTransport())
		registration.retireAfterFence()
		XCTAssertTrue(fixture.gateIsFree)
		XCTAssertFalse(registration.beginLiveTransport())
	}

	func testALiveWriteNeedsTheSameGuardianAndTheSameAnswer() throws {
		var authorized = true
		let registration = try armed(authorized: { authorized })
		XCTAssertTrue(registration.beginLiveTransport())
		registration.endLiveTransport()
		func assertLost(_ name: String, present: Bool = false, line: UInt = #line) {
			XCTAssertEqual(registration.guardianStillPresent(), present, name, line: line)
			XCTAssertFalse(registration.beginLiveTransport(), name, line: line)
			XCTAssertTrue(fixture.gateIsFree, name, line: line)
		}
		authorized = false
		assertLost("an approval taken back")
		authorized = true
		try fixture.publish(.draining)
		assertLost("a guardian that is stopping")
		try fixture.publish(generation: otherGeneration)
		assertLost("another guardian")
		try fixture.publish()
		_ = ergoptiFlock(fixture.singleton, LOCK_UN)
		assertLost("no guardian")
		XCTAssertEqual(ergoptiFlock(fixture.singleton, LOCK_EX | LOCK_NB), 0)
		try FileManager.default.removeItem(atPath: fixture.paths.acknowledgementPath(token: fixture.token))
		assertLost("no answer any more", present: true)
		registration.cancelBeforeActivation()
	}

	func testARetiredSessionSaysSoInItsOwnRecord() throws {
		let registration = try armed(), kept = fixture.home.path + "/kept"
		XCTAssertEqual(link(fixture.paths.recordPath(token: fixture.token), kept), 0)
		let before = try XCTUnwrap(FileManager.default.contents(atPath: kept).flatMap(LeaseGuardianRecord.parse))
		registration.retireAfterFence()
		let after = try XCTUnwrap(FileManager.default.contents(atPath: kept).flatMap(LeaseGuardianRecord.parse))
		XCTAssertEqual(after, LeaseGuardianRecord(token: before.token, nonce: before.nonce, ownerPID: before.ownerPID, state: .retired, runtime: .owned))
		XCTAssertEqual(fixture.records, [])
		XCTAssertEqual(fixture.acknowledgements, [])
	}

	func testARetiredSessionRemovesNothingOfAnotherOne() throws {
		let registration = try armed(), foreign = Data("foreign".utf8)
		for path in [fixture.paths.recordPath(token: fixture.token), fixture.paths.acknowledgementPath(token: fixture.token)] {
			try foreign.write(to: URL(fileURLWithPath: path), options: .atomic)
		}
		registration.retireAfterFence()
		XCTAssertEqual(FileManager.default.contents(atPath: fixture.paths.recordPath(token: fixture.token)), foreign)
		XCTAssertEqual(fixture.acknowledgement(), foreign)
	}

	func testACrashedSessionStaysVisibleToTheGuardian() throws {
		let registration = try armed()
		registration.closePreservingAbandonment()
		XCTAssertEqual(registration.childCloseDescriptors, [])
		XCTAssertFalse(registration.beginLiveTransport())
		XCTAssertTrue(fixture.gateIsFree)
		let path = fixture.paths.recordPath(token: fixture.token), reader = Darwin.open(path, O_RDWR | O_CLOEXEC)
		XCTAssertEqual(ergoptiFlock(reader, LOCK_EX | LOCK_NB), 0, "its lock is gone")
		Darwin.close(reader)
		XCTAssertEqual(FileManager.default.contents(atPath: path).flatMap(LeaseGuardianRecord.parse)?.state, .live)
		XCTAssertNotNil(fixture.acknowledgement())
	}

	func testARecordAlreadyThereIsNotTouched() throws {
		let owner = try fixture.own(fixture.record())
		XCTAssertFalse(fixture.registration(timeout: 0.05).arm())
		XCTAssertEqual(fixture.records, [fixture.token + ".lease"])
		XCTAssertEqual(FileManager.default.contents(atPath: fixture.paths.recordPath(token: fixture.token)), fixture.record().encoded)
		Darwin.close(owner)
	}
}
