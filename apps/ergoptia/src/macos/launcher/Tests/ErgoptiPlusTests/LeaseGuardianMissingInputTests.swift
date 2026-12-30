// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianMissingInputTests.swift

// ==============================================================================
// MODULE: Lease Guardian Missing Input Tests
// DESCRIPTION:
// A program started without a standard input gives the number 0 to the first file
// it opens. Zero is a file like any other: a keyboard session and its guardian
// must work with it, close it, and hide it from the programs they start.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianMissingInputTests: XCTestCase {
	private var fixture: LeaseGuardianFixture!
	private let fences = RecordedFences()

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws { try fixture.removeOnceIdle() }

	/// Leaves the number 0 free during `body`, then puts the standard input back.
	private func withoutInput<Result>(_ body: () throws -> Result) rethrows -> Result {
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 100)
		XCTAssertGreaterThanOrEqual(saved, 100)
		Darwin.close(STDIN_FILENO)
		defer {
			_ = dup2(saved, STDIN_FILENO)
			Darwin.close(saved)
		}
		return try body()
	}
	private var inputIsFree: Bool { fcntl(STDIN_FILENO, F_GETFD) == -1 }
	private func inputIs(_ path: String) -> Bool {
		var named = stat(), open = stat()
		return lstat(path, &named) == 0 && fstat(STDIN_FILENO, &open) == 0 && named.st_ino == open.st_ino && named.st_dev == open.st_dev
	}
	private func guardian() -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/absent/shared", ownedCLIPath: "/absent/owned",
			terminateProcess: { _ in }, generation: fixture.generation)
	}
	private func armed(_ session: LeaseGuardianRegistration) -> Bool {
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: self.fixture.generation) }
		defer { XCTAssertEqual(answered.wait(timeout: .now() + 10), .success) }
		return session.arm()
	}

	func testASessionWhoseRecordTakesTheNumberZeroWorksAndLetsItGo() throws {
		try fixture.startGuardian()
		let session = fixture.registration()
		withoutInput {
			XCTAssertTrue(armed(session))
			XCTAssertTrue(inputIs(fixture.paths.recordPath(token: fixture.token)))
			XCTAssertEqual(session.childCloseDescriptors.count, 3)
			XCTAssertTrue(session.childCloseDescriptors.contains(STDIN_FILENO), "a child must not receive it")
			session.retireAfterFence()
			XCTAssertTrue(inputIsFree)
			XCTAssertEqual(fixture.records, [], "its record is withdrawn")
		}
	}

	func testALaterReadThroughTheNumberZeroCounts() throws {
		try fixture.startGuardian()
		let session = fixture.registration()
		XCTAssertTrue(armed(session))
		withoutInput {
			XCTAssertTrue(session.beginLiveTransport(), "its answer is read again")
			session.endLiveTransport()
			session.retireAfterFence()
			XCTAssertEqual(fixture.acknowledgements, [], "its answer is withdrawn")
			XCTAssertTrue(inputIsFree)
		}
	}

	func testAGuardianWhoseLockTakesTheNumberZeroWorksAndLetsItGo() throws {
		let owner = try fixture.own(fixture.record())
		withoutInput {
			var running: RemapLeaseGuardianRuntime? = guardian()
			XCTAssertEqual(running?.processRecordsOnceForTesting(), true)
			XCTAssertTrue(inputIs(fixture.paths.singletonLock))
			XCTAssertNotNil(fixture.acknowledgement())
			Darwin.close(owner)
			LeaseGuardianFixture.until("revoked") { fences.calls.count == 2 }
			for call in fences.calls { XCTAssertTrue(call.closed.contains(STDIN_FILENO), "a child must not receive its lock") }
			LeaseGuardianFixture.until("cleaned") { fixture.records.isEmpty && fixture.acknowledgements.isEmpty }
			running = nil
			LeaseGuardianFixture.until("its lock is closed") { inputIsFree }
		}
	}

	func testALeftAnswerReadThroughTheNumberZeroIsRevoked() throws {
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		let answer = try XCTUnwrap(fixture.record().acknowledgement(guardianGeneration: fixture.nonce))
		try answer.write(to: URL(fileURLWithPath: fixture.paths.acknowledgementPath(token: fixture.token)))
		withoutInput {
			// A folder there wakes the guardian without holding a number.
			XCTAssertEqual(mkdir(fixture.paths.records + "/wake", 0o700), 0)
			LeaseGuardianFixture.until("revoked") { fences.calls.count == 2 }
			LeaseGuardianFixture.until("withdrawn") { fixture.acknowledgements.isEmpty }
		}
	}

	func testASessionWatchedThroughTheNumberZeroIsRevoked() throws {
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		let staged = fixture.home.path + "/staged"
		try XCTUnwrap(fixture.record().encoded).write(to: URL(fileURLWithPath: staged))
		let owner = try fixture.open(staged)
		XCTAssertEqual(ergoptiFlock(owner, LOCK_EX | LOCK_NB), 0)
		withoutInput {
			XCTAssertEqual(link(staged, fixture.paths.recordPath(token: fixture.token)), 0)
			LeaseGuardianFixture.until("answered") { fixture.acknowledgement() != nil }
			XCTAssertTrue(inputIs(staged), "the guardian waits on it")
			Darwin.close(owner)
			LeaseGuardianFixture.until("revoked") { fences.calls.count == 2 }
			for call in fences.calls { XCTAssertTrue(call.closed.contains(STDIN_FILENO)) }
			LeaseGuardianFixture.until("let go") { fixture.records.isEmpty && inputIsFree }
		}
	}

	func testAFileWrittenThroughTheNumberZeroIsWhole() {
		let path = fixture.home.path + "/written", text = Data("whole".utf8)
		withoutInput {
			XCTAssertTrue(writeGuardianFileAtomically(data: text, path: path, directory: fixture.home.path))
			XCTAssertTrue(inputIsFree)
		}
		XCTAssertEqual(FileManager.default.contents(atPath: path), text)
	}

	func testALockHeldUnderTheNumberZeroIsSeen() throws {
		try fixture.startGuardian()
		withoutInput {
			XCTAssertEqual(Darwin.open(fixture.paths.singletonLock, O_RDWR | O_CLOEXEC), STDIN_FILENO)
			XCTAssertTrue(guardianSingletonIsExclusivelyHeld(descriptor: STDIN_FILENO))
		}
	}
}
