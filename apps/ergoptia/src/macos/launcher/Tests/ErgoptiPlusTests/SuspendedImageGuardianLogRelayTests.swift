// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageGuardianLogRelayTests.swift

// ==============================================================================
// MODULE: Suspended Image Guardian Log and Relay Tests
// DESCRIPTION:
// What the local AI engine and its sign-in relay say is kept in the day's log,
// whole, before the guardian tells their end; neither is left behind when the
// caller can no longer be told.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageGuardianLogRelayTests: XCTestCase {
	private var scene: SuspendedImageGuardianScene!

	/// A child that died early must fail its test, not end this process by a pipe's signal.
	override func setUpWithError() throws { _ = Darwin.signal(SIGPIPE, SIG_IGN); scene = try SuspendedImageGuardianScene() }
	override func tearDownWithError() throws { try scene.remove() }

	private func keepLogs() { scene.request["log_directory"] = scene.logs }
	/// Releases the engine and gives everything said after IMAGE_READY.
	private func released(_ guardian: LauncherRoleProcess, line: UInt = #line) throws -> [String] {
		XCTAssertEqual(guardian.next()?.hasPrefix("V1 IMAGE_READY "), true, line: line)
		try scene.release()
		guardian.say("ACTIVATE\n")
		return guardian.rest()
	}

	func testBothStreamsOfTheEngineReachTheDaysLogBeforeItsEnd() throws {
		keepLogs()
		try scene.serve("echo out; echo oops >&2; printf tail; exit 5")
		let guardian = try scene.start()
		XCTAssertEqual(try released(guardian), ["V1 ACTIVE", "V1 LOGS_CLOSED 0"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertEqual(try scene.logged().sorted(), ["oops", "out", "tail"])
		guardian.end()
	}

	func testAnEngineWhoseWordsCannotBeKeptIsEnded() throws {
		keepLogs()
		try scene.serve("printf '\\377\\n'; exec sleep 60")
		let guardian = try scene.start()
		let said = try released(guardian)
		XCTAssertEqual(said.filter { !$0.hasPrefix("V1 PENDING ") },
			["V1 ACTIVE", "V1 LOGS_CLOSED \(EILSEQ)"] + suspendedImageRetired(128 + SIGTERM))
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	/// A helper that left the engine's group still holds its output: the end waits for the
	/// last of its words, says once that it waits, and keeps the first account of the relay.
	func testTheEndWaitsForTheLastWordsOfAHelperThatOutlivesTheEngine() throws {
		keepLogs()
		try scene.addRelay(scene.relayLine + "; exec sleep 60")
		try scene.serve("LC_ALL=C /usr/bin/perl -MPOSIX -e 'setsid(); sleep 7; print \"late\\n\"' & sleep 0.3; exit 5")
		let guardian = try scene.start()
		XCTAssertEqual(guardian.next(), "V1 RELAY 4321 \(scene.token)")
		let said = try released(guardian)
		XCTAssertEqual(said, ["V1 ACTIVE", "V1 PENDING \(EIO)", "V1 LOGS_CLOSED 0", "V1 RELAY_CLOSED \(ETIMEDOUT)"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 74, "a relay that had to be killed is a failure")
		XCTAssertEqual(try scene.logged(), ["late"])
		guardian.end()
	}

	func testARelayThatEndsBadlyIsSaidAndFailsTheGuardian() throws {
		try scene.addRelay(scene.relayLine + "; cat; exit 1")
		let guardian = try scene.start()
		XCTAssertEqual(guardian.next(), "V1 RELAY 4321 \(scene.token)")
		XCTAssertEqual(try released(guardian), ["V1 ACTIVE", "V1 RELAY_CLOSED \(EIO)"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 74)
		guardian.end()
	}

	func testWithoutALogTheRelaysComplaintsNeverReachTheCaller() throws {
		try scene.addRelay("echo complaint >&2; " + scene.relayLine + "; cat")
		let guardian = try scene.start()
		XCTAssertEqual(guardian.next(), "V1 RELAY 4321 \(scene.token)")
		XCTAssertEqual(try released(guardian), ["V1 ACTIVE", "V1 RELAY_CLOSED 0"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	/// More than a pipe holds, before the relay's line and after its input ends: the
	/// guardian keeps reading while it waits, so the relay is never stuck.
	func testATalkativeRelayIsReadWhileItIsAwaited() throws {
		keepLogs()
		let flood = "awk 'BEGIN { for (i = 0; i < 6000; i++) print \"0123456789012345678901234567890123456789\" }' >&2"
		try scene.addRelay("\(flood); \(scene.relayLine); cat; \(flood); printf goodbye >&2")
		let guardian = try scene.start()
		XCTAssertEqual(guardian.next(), "V1 RELAY 4321 \(scene.token)")
		XCTAssertEqual(try released(guardian).filter { !$0.hasPrefix("V1 PENDING ") },
			["V1 ACTIVE", "V1 LOGS_CLOSED 0", "V1 RELAY_CLOSED 0"] + suspendedImageRetired(5))
		XCTAssertEqual(guardian.exit(), 0)
		let kept = try scene.logged()
		XCTAssertEqual(kept.count, 12_001)
		XCTAssertEqual(kept.last, "goodbye")
		guardian.end()
	}

	// =============================================
	// ===== 1.1) A caller that no longer reads =====
	// =============================================

	/// The relay is waited for and its last words kept, though nobody can be told.
	func testARefusalThatCannotBeToldStillEndsTheRelayAndKeepsItsWords() throws {
		keepLogs()
		try scene.addRelay("sleep 0.3; " + scene.relayLine + "; cat; sleep 0.5; printf bye >&2; echo ended > ended")
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
		guardian.stopListening()
		guardian.say(try scene.line())
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertTrue(scene.exists("ended"), "the relay is waited for")
		XCTAssertEqual(try scene.logged(), ["bye"])
		guardian.end()
	}

	func testARelayRefusalThatCannotBeToldStillKeepsTheRelaysWords() throws {
		keepLogs()
		try scene.addRelay("sleep 0.3; printf refused >&2; exec >&-; cat >/dev/null")
		let guardian = try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag])
		guardian.stopListening()
		guardian.say(try scene.line())
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertEqual(try scene.logged(), ["refused"])
		guardian.end()
	}

	func testAnEngineWhoseReadinessCannotBeToldIsEndedAtOnce() throws {
		scene.request["remaining_ms"] = 30_000
		let was = Darwin.signal(SIGPIPE, SIG_DFL)
		let started = Result { try LauncherRoleProcess([OwnedSuspendedImageGuardian.flag]) }
		_ = Darwin.signal(SIGPIPE, was)
		let guardian = try started.get()
		guardian.stopListening()
		guardian.say(try scene.line())
		XCTAssertEqual(guardian.exit(), 74, "it ends by itself, long before the admission would")
		guardian.end()
	}

	// ============================================
	// ===== 1.2) Secrets written too early =====
	// ============================================

	/// The secrets belong to an engine already inspected: written sooner, it never runs.
	func testSecretsWrittenBeforeTheEngineIsInspectedEndIt() throws {
		for path in [scene.session, scene.network] {
			try scene.write("", scene.session); try scene.write("", scene.network)
			try scene.addRelay("printf secret >> '\(path)'; \(scene.relayLine); cat")
			let guardian = try scene.start()
			XCTAssertEqual(guardian.next(), "V1 RELAY 4321 \(scene.token)")
			let said = guardian.rest()
			XCTAssertEqual(said.filter { !$0.hasPrefix("V1 PENDING ") },
				["V1 RELAY_CLOSED 0"] + suspendedImageRetired(128 + SIGKILL), path)
			XCTAssertEqual(guardian.exit(), 0, path)
			guardian.end()
		}
	}
}
#endif
