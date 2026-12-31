// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianNumberZeroTests.swift

// ==============================================================================
// MODULE: Lease Guardian Number Zero Tests
// DESCRIPTION:
// Each file of the guardian and of a session may be the one that takes the
// number of a missing standard input. It works as any other, is named to the
// children that must not keep it, and its number is given back.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// Answers each launchctl command as told.
private final class ToldLaunchctl: GuardianLaunchctlRunning {
	private var answers: [Bool]
	private(set) var words: [String] = []
	init(_ answers: Bool...) { self.answers = answers }
	func run(arguments: [String]) -> Bool {
		words.append(arguments[0])
		return answers.isEmpty ? false : answers.removeFirst()
	}
}

final class LeaseGuardianNumberZeroTests: XCTestCase {
	private let second = String(repeating: "2", count: 32)
	private var fixture: LeaseGuardianFixture!
	private let fences = RecordedFences()

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws { try fixture.removeOnceIdle() }

	private func guardian(probed: @escaping () -> Void = {}, contended: @escaping () -> Void = {}) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/bin/ls", ownedCLIPath: "/bin/sh",
			terminateProcess: { _ in }, singletonProbeObserved: probed, singletonContentionObserved: contended,
			generation: fixture.generation)
	}
	/// Leaves the answer of a session that is no more.
	private func leaveAnswer() throws {
		let answer = try XCTUnwrap(fixture.record().acknowledgement(guardianGeneration: fixture.nonce))
		try answer.write(to: URL(fileURLWithPath: fixture.paths.acknowledgementPath(token: fixture.token)))
	}
	/// Puts a record nobody can watch under the token, so that only its text is read.
	private func putUnwatched(_ record: LeaseGuardianRecord) throws {
		// The guardian looks as soon as the name appears: the file is ready by then.
		let staged = fixture.home.path + "/staged"
		try XCTUnwrap(record.encoded).write(to: URL(fileURLWithPath: staged))
		XCTAssertEqual(chmod(staged, 0o400), 0)
		XCTAssertEqual(rename(staged, fixture.paths.recordPath(token: fixture.token)), 0)
	}
	private func wake() { XCTAssertEqual(mkdir(fixture.paths.records + "/wake", 0o700), 0) }

	/// Runs `body` with a session armed by a guardian whose file at `path` came last, under the number 0.
	private func withSession(reaching path: String, _ body: (LeaseGuardianRegistration) throws -> Void) throws {
		try fixture.startGuardian()
		let aside = fixture.home.path + "/aside", session = fixture.registration()
		XCTAssertEqual(rename(path, aside), 0)
		// A link is never followed: the session waits for the real file.
		XCTAssertEqual(symlink("/dev/null", path), 0)
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: self.fixture.generation) }
		let ended = DispatchSemaphore(value: 0), armed = ManagedLocked<Bool>(false)
		try withoutInput {
			holdInput()
			Thread.detachNewThread {
				let answer = session.arm()
				armed.change { $0 = answer }
				ended.signal()
			}
			XCTAssertEqual(answered.wait(timeout: .now() + 10), .success)
			freeInput()
			XCTAssertEqual(rename(aside, path), 0)
			XCTAssertEqual(ended.wait(timeout: .now() + 10), .success)
			XCTAssertTrue(armed.value)
			XCTAssertTrue(inputIs(path))
			XCTAssertTrue(session.childCloseDescriptors.contains(STDIN_FILENO), "a child must not receive it")
			try body(session)
			session.retireAfterFence()
			XCTAssertTrue(inputIsFree)
		}
	}

	func testASessionReachesTheLockOfItsGuardianUnderTheNumberZero() throws {
		try withSession(reaching: fixture.paths.singletonLock) { session in
			XCTAssertTrue(session.guardianStillPresent())
		}
	}

	func testASessionReachesTheGateUnderTheNumberZero() throws {
		try withSession(reaching: fixture.paths.activationGate) { session in
			XCTAssertTrue(session.beginLiveTransport())
			XCTAssertFalse(fixture.gateIsFree)
			session.endLiveTransport()
			XCTAssertTrue(fixture.gateIsFree, "the guardian may stop between two writes")
		}
	}

	func testAGuardianWhoseGateTakesTheNumberZeroWorksAndLetsItGo() throws {
		withoutInput {
			holdInput()
			var running: RemapLeaseGuardianRuntime? = guardian(probed: { self.freeInput() })
			XCTAssertEqual(running?.processRecordsOnceForTesting(), true)
			XCTAssertTrue(inputIs(fixture.paths.activationGate))
			XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths))
			running = nil
			LeaseGuardianFixture.until("its gate is closed") { inputIsFree }
		}
	}

	func testARevocationOfALeftAnswerIsToldOfTheNumberZero() throws {
		try leaveAnswer()
		withoutInput {
			let running = guardian()
			XCTAssertTrue(running.processRecordsOnceForTesting())
			XCTAssertTrue(inputIs(fixture.paths.singletonLock))
			LeaseGuardianFixture.until("withdrawn") { fixture.acknowledgements.isEmpty }
			XCTAssertGreaterThanOrEqual(fences.calls.count, 2)
			for call in fences.calls { XCTAssertTrue(call.closed.contains(STDIN_FILENO), "a child must not receive its lock") }
		}
	}

	func testTheRecordsFolderIsWatchedUnderTheNumberZero() throws {
		let probe = try fixture.open(fixture.paths.singletonLock)
		XCTAssertEqual(ergoptiFlock(probe, LOCK_SH | LOCK_NB), 0)
		withoutInput {
			holdInput()
			// The guardian has opened its lock and its gate when it meets this probe.
			var running: RemapLeaseGuardianRuntime? = guardian(contended: { Darwin.close(probe); self.freeInput() })
			XCTAssertEqual(running?.startObservingForTesting(), true)
			XCTAssertTrue(inputIs(fixture.paths.records))
			running = nil
			LeaseGuardianFixture.until("its folder is closed") { inputIsFree }
		}
	}

	func testARefusedFileUnderTheNumberZeroIsClosed() throws {
		XCTAssertEqual(mkfifo(fixture.paths.singletonLock, 0o600), 0)
		withoutInput {
			XCTAssertFalse(guardian().processRecordsOnceForTesting())
			XCTAssertTrue(inputIsFree)
		}
		XCTAssertEqual(unlink(fixture.paths.singletonLock), 0)
	}

	func testARefusedRecordUnderTheNumberZeroIsClosed() throws {
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		let staged = fixture.home.path + "/staged"
		try XCTUnwrap(fixture.record(second).encoded).write(to: URL(fileURLWithPath: staged))
		let owner = try fixture.open(staged)
		XCTAssertEqual(ergoptiFlock(owner, LOCK_EX | LOCK_NB), 0)
		withoutInput {
			// The pipe comes first in the order of the tokens.
			XCTAssertEqual(mkfifo(fixture.paths.recordPath(token: fixture.token), 0o600), 0)
			XCTAssertEqual(link(staged, fixture.paths.recordPath(token: second)), 0)
			LeaseGuardianFixture.until("answered") { fixture.acknowledgement(second) != nil }
			XCTAssertTrue(inputIs(staged), "the number the pipe took was free again")
			Darwin.close(owner)
			LeaseGuardianFixture.until("cleaned") { !fixture.records.contains(second + ".lease") }
		}
	}

	func testARecordReadUnderTheNumberZeroJustifiesItsAnswer() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		try putUnwatched(fixture.record())
		try leaveAnswer()
		withoutInput {
			wake()
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			XCTAssertEqual(fences.calls, [], "the session still lives")
		}
		XCTAssertEqual(fixture.acknowledgements, [fixture.token + ".armed"])
	}

	func testARecordReadUnderTheNumberZeroNamesItsRuntime() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let running = guardian()
		XCTAssertTrue(running.startObservingForTesting())
		try putUnwatched(LeaseGuardianRecord(token: fixture.token, nonce: fixture.generation, ownerPID: getpid(), state: .live, runtime: .owned))
		try leaveAnswer()
		withoutInput {
			wake()
			LeaseGuardianFixture.until("withdrawn") { fixture.acknowledgements.isEmpty }
		}
		XCTAssertEqual(Set(fences.calls.map(\.endpoint)), ["/bin/sh"])
	}

	func testAGuardianIsFoundWellThroughTheNumberZero() throws {
		try fixture.startGuardian()
		withoutInput {
			XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths))
			XCTAssertTrue(inputIsFree)
		}
		fixture.stopGuardian()
		XCTAssertEqual(unlink(fixture.paths.singletonLock), 0)
		withoutInput {
			XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
			XCTAssertTrue(inputIsFree, "a gate without a lock is closed too")
		}
	}

	func testTheAgentIsRecognisedThroughTheNumberZero() throws {
		let folder = fixture.home.path + "/Library/LaunchAgents", program = "/Applications/Launcher"
		try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		try Data(legacyGuardianPlist(executablePath: program).utf8).write(to: URL(fileURLWithPath: folder + "/" + kRemapGuardianPlistName))
		let run = ToldLaunchctl(true)
		withoutInput {
			XCTAssertTrue(ensureLegacyRemapGuardianRegistered(executablePath: program, runner: run, homeDirectory: fixture.home.path,
				guardianHealth: { _ in true }))
			XCTAssertTrue(inputIsFree)
		}
		XCTAssertEqual(run.words, ["print"], "it is kept as it is")
	}
}
