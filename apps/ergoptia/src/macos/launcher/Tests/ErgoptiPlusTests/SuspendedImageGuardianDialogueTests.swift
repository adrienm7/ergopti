// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageGuardianDialogueTests.swift

// ==============================================================================
// MODULE: Suspended Image Guardian Dialogue Tests
// DESCRIPTION:
// The guardian of the local AI engine as its caller finds it: the signals it
// outlives, the requests and programs it refuses, the deadlines it holds, and
// the processor it leaves alone while it waits.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageGuardianDialogueTests: XCTestCase {
	private var scene: SuspendedImageGuardianScene!
	private let ready = "V1 IMAGE_READY "

	/// A child that died early must fail its test, not end this process by a pipe's signal.
	override func setUpWithError() throws { _ = Darwin.signal(SIGPIPE, SIG_IGN); scene = try SuspendedImageGuardianScene() }
	override func tearDownWithError() throws { try scene.remove() }

	/// What the guardian says and how it ends, apart from saying that it still waits.
	private func told(_ guardian: LauncherRoleProcess) -> [String] { guardian.rest().filter { !$0.hasPrefix("V1 PENDING ") } }
	private func assertRefused(_ error: Int32, _ guardian: LauncherRoleProcess, line: UInt = #line) {
		XCTAssertEqual(guardian.rest(), ["V1 REFUSED \(error)"], line: line)
		XCTAssertEqual(guardian.exit(), 0, line: line)
		guardian.end()
	}

	func testTheRoleIsAskedForByItsOwnWordAlone() {
		XCTAssertTrue(OwnedSuspendedImageGuardian.handles(arguments: ["launcher", "--owned-suspended-image-guardian"]))
		XCTAssertFalse(OwnedSuspendedImageGuardian.handles(arguments: ["launcher"]))
		XCTAssertFalse(OwnedSuspendedImageGuardian.handles(arguments: ["launcher", "--other"]))
	}

	func testOneWordMoreIsAUsageError() throws {
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag, "more"])
		guardian.say(try scene.line())
		XCTAssertEqual(guardian.exit(), 64)
		XCTAssertEqual(guardian.rest(), [])
		guardian.end()
	}

	/// Its caller cannot end it by a signal while it holds an engine.
	func testItOutlivesTheSignalsThatWouldDropItsEngine() throws {
		let kinds = [SIGTERM, SIGINT, SIGPIPE]
		// The child starts with the system's own answers; this process has its back at once.
		let before = kinds.map { Darwin.signal($0, SIG_DFL) }
		let started = Result { try scene.start() }
		for (kind, was) in zip(kinds, before) { _ = Darwin.signal(kind, was) }
		let guardian = try started.get()
		XCTAssertEqual(guardian.next()?.hasPrefix(ready), true)
		for kind in kinds { XCTAssertEqual(kill(guardian.process, kind), 0) }
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		try scene.release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["V1 ACTIVE"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	/// A caller that ignores the death of its children hands that on: the guardian takes it
	/// back, or it could never collect its engine.
	func testTheEnginesEndIsReadThoughTheCallerIgnoresItsChildren() throws {
		let was = Darwin.signal(SIGCHLD, SIG_IGN)
		let started = Result { try scene.start() }
		_ = Darwin.signal(SIGCHLD, was)
		let guardian = try started.get()
		XCTAssertEqual(guardian.next()?.hasPrefix(ready), true)
		try scene.release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["V1 ACTIVE"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	func testALineTooLongToBeARequestEndsItUnanswered() throws {
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
		guardian.say(String(repeating: "a", count: 65_537) + "\n")
		XCTAssertEqual(guardian.rest(), [])
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	/// An input that cannot be read is a caller that is gone, not one to wait for.
	func testAnInputThatCannotBeReadEndsItAtOnce() throws {
		let program = try OwnedProgramForwardingTests.launcherExecutable().path
		var actions: posix_spawn_file_actions_t?, child: pid_t = 0
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		XCTAssertEqual(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_WRONLY, 0), 0)
		XCTAssertEqual(posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, scene.home.path + "/said", O_WRONLY | O_CREAT, 0o600), 0)
		var argv: [UnsafeMutablePointer<CChar>?] = [strdup(program), strdup(OwnedSuspendedImageGuardian.flag), nil]
		var envp: [UnsafeMutablePointer<CChar>?] = ProcessInfo.processInfo.environment.map { strdup($0.key + "=" + $0.value) } + [nil]
		defer { (argv + envp).forEach { free($0) } }
		XCTAssertEqual(posix_spawn(&child, program, &actions, nil, &argv, &envp), 0)
		guard child > 0 else { return }
		var status: Int32 = 0, collected = false
		let deadline = Date(timeIntervalSinceNow: 10)
		while !collected && Date() < deadline {
			collected = waitpid(child, &status, WNOHANG) == child
			if !collected { usleep(LauncherTimings.testFastPoll.microseconds) }
		}
		if !collected {
			kill(child, SIGKILL)
			while waitpid(child, &status, 0) == -1 && errno == EINTR {}
		}
		XCTAssertTrue(collected, "it ends long before the thirty seconds it gives a request")
		XCTAssertEqual(status, 0)
		XCTAssertEqual(try scene.text("said"), "")
	}

	func testAnAdmissionThatEndedBeforeTheRequestArrivedIsToldAsLate() throws {
		scene.request["remaining_ms"] = 100
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		guardian.say(try scene.line())
		assertRefused(ETIMEDOUT, guardian)
	}

	func testACallerThatNeverSaysItsRequestIsToldAfterThirtySeconds() throws {
		let began = ProcessInfo.processInfo.systemUptime
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
		// Each wait for a line is twenty seconds long: the answer comes during the second.
		var said = guardian.next()
		if said == nil { said = guardian.next() }
		XCTAssertEqual(said, "V1 REFUSED \(ETIMEDOUT)")
		XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - began, 30)
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	/// A released engine is no longer under the deadline of its admission.
	func testAReleasedEngineOutlivesTheAdmission() throws {
		scene.request["remaining_ms"] = 2_000
		try scene.serve("sleep 3; exit 5")
		let guardian = try scene.start()
		XCTAssertEqual(guardian.next()?.hasPrefix(ready), true)
		try scene.release()
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["V1 ACTIVE"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	func testAnEngineThatCannotBeStartedIsRefusedWithItsReason() throws {
		XCTAssertEqual(chmod(scene.engine, 0o600), 0)
		assertRefused(EACCES, try scene.start())
	}

	/// The worker is admitted on its signature, even with the very bytes the request expects.
	func testAWorkerNobodySignedIsRefused() throws {
		let text = "#!/bin/sh\n"
		XCTAssertEqual(unlink(scene.worker), 0)
		try Data(text.utf8).write(to: URL(fileURLWithPath: scene.worker))
		XCTAssertEqual(chmod(scene.worker, 0o755), 0)
		var identity = stat()
		XCTAssertEqual(lstat(scene.worker, &identity), 0)
		scene.request["outgoing_inode"] = String(identity.st_ino)
		scene.request["outgoing_sha256"] = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
		assertRefused(ESTALE, try scene.start())
	}

	/// The worker is read in pieces to its last byte, also when that byte stands alone.
	func testAWorkerOfOneBytePastAPieceIsReadWhole() throws {
		let head = "#!/bin/sh\n"
		try scene.remove()
		scene = try SuspendedImageGuardianScene(workerBytes: Data((head + String(repeating: "#", count: 4097 - head.utf8.count)).utf8))
		let guardian = try scene.start()
		XCTAssertEqual(guardian.next()?.hasPrefix(ready), true)
		guardian.say("CANCEL\n")
		XCTAssertEqual(told(guardian), suspendedImageRetired(128 + SIGKILL))
		guardian.end()
	}

	// ==========================================
	// ===== 1.1) The processor it leaves =====
	// ==========================================

	/// The processor time of the children this test has collected.
	private func childrenSeconds() -> Double {
		var usage = tms()
		_ = times(&usage)
		return Double(usage.tms_cutime + usage.tms_cstime) / Double(sysconf(_SC_CLK_TCK))
	}

	func testItWaitsForItsRequestAndItsReleaseWithoutBurningTheProcessor() throws {
		for stage in ["request", "release"] {
			let before = childrenSeconds()
			let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
			if stage == "release" {
				guardian.say(try scene.line())
				XCTAssertEqual(guardian.next()?.hasPrefix(ready), true)
			}
			for _ in 0..<30 { usleep(LauncherTimings.testCensusPoll.microseconds) }
			if stage == "release" { guardian.say("CANCEL\n") }
			guardian.hangUp()
			_ = guardian.rest()
			XCTAssertEqual(guardian.exit(), 0, stage)
			XCTAssertLessThan(childrenSeconds() - before, 1.5, "waiting for the \(stage)")
			guardian.end()
		}
	}
}
#endif
