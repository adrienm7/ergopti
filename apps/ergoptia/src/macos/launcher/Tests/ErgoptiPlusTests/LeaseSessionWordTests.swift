// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseSessionWordTests.swift

// ==============================================================================
// MODULE: Lease Session Word Tests
// DESCRIPTION:
// The words and numbers the engine and the two processes of a session agree on,
// what the channel of the inner process answers once its owner left, and the
// lines that say why a revocation failed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseSessionWordTests: XCTestCase {
	override func setUp() { super.setUp(); ignoreBrokenPipesAsARole() }

	private let token = "0123456789abcdef0123456789abcdef"

	private var identity: LeaseIdentity {
		LeaseIdentity(cliPath: kCanonicalKarabinerCLIPath, token: token, modeName: "ergopti_mode_" + token,
			revokedName: "ergopti_revoked_" + token, initialMode: 1, heartbeatSeconds: 5)
	}

	func testTheWordsTheEngineSendsAndWhatItAssumes() {
		XCTAssertEqual(kKarabinerLeaseWorkerFlag, "--karabiner-lease-worker")
		XCTAssertEqual(kKarabinerLeaseRevokeFlag, "--karabiner-lease-revoke")
		let arguments = ["launcher", kKarabinerLeaseRevokeFlag, kCanonicalKarabinerCLIPath, "ergopti_mode_" + token, "ergopti_revoked_" + token]
		XCTAssertEqual(LeaseIdentity.parse(arguments: arguments, role: .revoke)?.heartbeatSeconds, 5)
		XCTAssertNil(LeaseExecutableIdentity.parse(device: "1:", inode: "2"), "a sign that is no digit")
		XCTAssertEqual(LeaseExecutableIdentity.parse(device: "19", inode: "90"), LeaseExecutableIdentity(device: "19", inode: "90"))
		for line in ["PING  1", "PING 1 "] {
			XCTAssertEqual(classifyLeaseParentBatch([line]) { true }, .malformed, line)
		}
	}

	func testARunWithoutAWordIsAWrongRequest() {
		XCTAssertEqual(KarabinerLeaseWorker.run(arguments: ["launcher"]), LeaseWorkerExit.invalidArguments.rawValue)
	}

	func testAnInterruptedLookAsksThreeTimesMoreOnly() {
		var descriptor = pollfd(fd: 0, events: 0, revents: 0), calls = 0
		let result = pollLeaseBoundary(&descriptor) { _, _ in calls += 1; errno = EINTR; return -1 }
		XCTAssertEqual(result, -1)
		XCTAssertEqual(calls, 4)
	}

	func testAStoppedSessionTakesNoOrderAnyMore() {
		var machine = LeaseOuterStateMachine(initialMode: 1)
		_ = machine.start()
		_ = machine.receiveInner(.ready(1))
		_ = machine.innerLost()
		XCTAssertTrue(machine.stopping)
		XCTAssertEqual(machine.receiveParent(line: "PING 1"), [])
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [])
		XCTAssertNil(machine.inFlight)
	}

	// ===== The channel of the inner process =====

	private var polls = 0
	private func withChannel(_ body: (SocketLeaseInnerChannel, Int32) -> Void) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		defer { Darwin.close(ends[0]); Darwin.close(ends[1]) }
		polls = 0
		body(SocketLeaseInnerChannel(descriptor: ends[0], poller: { descriptor, timeout in
			self.polls += 1
			return pollLeaseDescriptor(&descriptor, timeout)
		}), ends[1])
	}

	func testTheLatestModeReplacesTheOneNotBegun() {
		withChannel { channel, outer in
			XCTAssertTrue(writeLeaseLine("SET 2\nSET 1", to: outer))
			XCTAssertEqual(channel.nextEvent(timeout: 5), .command(.setMode(1)))
			XCTAssertEqual(channel.nextEvent(timeout: 0), .outerSilent)
		}
	}

	func testAnOwnerThatOnlyEndsItsWritingIsGone() {
		withChannel { channel, outer in
			XCTAssertEqual(shutdown(outer, Int32(SHUT_WR)), 0)
			XCTAssertEqual(channel.nextEvent(timeout: 1), .peerClosed)
		}
	}

	func testAnOwnerGoneAsTheTimeEndsIsNotTakenForASilentOne() {
		withChannel { channel, outer in
			XCTAssertEqual(shutdown(outer, Int32(SHUT_WR)), 0)
			XCTAssertEqual(channel.nextEvent(timeout: 0), .peerClosed)
		}
	}

	func testASettledChannelAsksItsSocketNothingMore() {
		for (words, event, interruption) in [("", LeaseInnerChannelEvent.peerClosed, LeaseCLIInterruption.peerClosed),
			("UNKNOWN\n", .malformed, .malformed)] {
			withChannel { channel, outer in
				_ = words.withCString { Darwin.write(outer, $0, strlen($0)) }
				// A Mac tells at once that an owner that ends its writing is gone, and its last words are then dropped.
				if words.isEmpty { XCTAssertEqual(shutdown(outer, Int32(SHUT_WR)), 0) }
				XCTAssertEqual(channel.nextEvent(timeout: 5), event)
				let asked = polls
				XCTAssertEqual(channel.nextEvent(timeout: 5), event)
				XCTAssertEqual(channel.pollInterruption(), interruption)
				XCTAssertEqual(polls, asked)
			}
		}
	}

	// ===== The revocation =====

	private final class Answering: LeaseCLIExecuting {
		var answers: [LeaseCLIResult], payloads: [String] = []
		init(_ answers: [LeaseCLIResult]) { self.answers = answers }
		func execute(cliPath: String, payload: String, timeout: TimeInterval, interruption: () -> LeaseCLIInterruption) -> LeaseCLIResult {
			payloads.append(payload)
			return answers.count > 1 ? answers.removeFirst() : answers[0]
		}
	}

	func testAnOrderInterruptedByTheLossWritesNothingAfterIt() {
		final class Channel: LeaseInnerChannel {
			var events: [LeaseInnerChannelEvent] = [.command(.setMode(2)), .command(.setMode(1))]
			func nextEvent(timeout: TimeInterval) -> LeaseInnerChannelEvent { events.isEmpty ? .peerClosed : events.removeFirst() }
			func pollInterruption() -> LeaseCLIInterruption { .none }
			func send(_ acknowledgement: LeaseInnerAcknowledgement) -> Bool { true }
		}
		let tool = Answering([.interrupted(.peerClosed), .success])
		XCTAssertEqual(KarabinerLeaseInnerRuntime(identity: identity, channel: Channel(), executor: tool, sleep: { _ in }).run(), 0)
		let fence = LeasePayloads.fence(identity: identity)
		XCTAssertEqual(tool.payloads, [LeasePayloads.mode(identity: identity, mode: 2), fence, fence])
	}

	func testTheShortestWaitBeforeTheSecondProofIsAMicrosecond() {
		var times: [TimeInterval] = [0, 0.249_999_9, 1], pauses: [useconds_t] = []
		XCTAssertTrue(transportLeaseFenceUntilRepeatedSuccess(identity: identity, cliPath: "/tool", executor: Answering([.success]),
			cliTimeout: 1, fenceConfirmationGrace: 0.25, uptime: { times.removeFirst() }, sleep: { pauses.append($0) }))
		XCTAssertEqual(pauses, [1])
	}

	// ===== What a failure leaves to read =====

	private func journal() -> String {
		(try? String(contentsOfFile: LauncherLog.filePath, encoding: .utf8)) ?? ""
	}
	private func count(_ words: String) -> Int { journal().components(separatedBy: words).count - 1 }
	private func skipWhereNothingIsLogged() throws {
		try XCTSkipIf(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
			"the worker writes no line under this test runner")
	}

	func testEachKindOfFailedRevocationIsNamedInTheLog() throws {
		try skipWhereNothingIsLogged()
		let failures: [(LeaseCLIResult, String)] = [(.failed(3), "exit status 3"), (.timedOut, "timeout"),
			(.interrupted(.none), "empty interruption"), (.interrupted(.stop), "STOP interruption"),
			(.interrupted(.peerClosed), "peer-closed interruption"), (.interrupted(.malformed), "malformed-protocol interruption"),
			(.spawnFailed(13), "spawn failed with errno 13"), (.diagnosticOutput, "unexpected diagnostic output"),
			(.diagnosticReadFailed(5), "diagnostic read failed with errno 5")]
		for (failure, words) in failures {
			let line = "remap lease fence transport failed (\(words)); retrying exact revocation."
			let before = count(line)
			XCTAssertTrue(transportLeaseFenceUntilRepeatedSuccess(identity: identity, cliPath: "/tool", executor: Answering([failure, .success]),
				cliTimeout: 1, fenceConfirmationGrace: 0, uptime: { 0 }, sleep: { _ in }))
			XCTAssertEqual(count(line), before + 1, words)
		}
	}

	private struct NoInner: LeaseInnerSpawning { func spawn(identity: LeaseIdentity) -> SpawnedLeaseInner? { nil } }

	func testOnlyARevocationGivenUpIsLeftToTheGuardianInTheLog() throws {
		try skipWhereNothingIsLogged()
		let line = "remap lease worker exhausted its bounded fence recovery; leaving the durable record for guardian reconciliation."
		func revoke(_ answer: LeaseCLIResult) -> Int32 {
			KarabinerLeaseOuterRuntime(identity: identity, detached: true, spawner: NoInner(), guardianRegistration: nil,
				recoveryExecutor: Answering([answer]), diagnostic: { _ in }).run()
		}
		let before = count(line)
		XCTAssertEqual(revoke(.success), 0)
		XCTAssertEqual(count(line), before)
		XCTAssertEqual(revoke(.spawnFailed(2)), LeaseWorkerExit.innerFailed.rawValue)
		XCTAssertEqual(count(line), before + 1)
	}

	func testReplacementsThatAllLeaveAreLeftToTheGuardianInTheLog() throws {
		try skipWhereNothingIsLogged()
		let line = "remap lease worker exhausted its bounded fence recovery; leaving the durable record for guardian reconciliation."
		let before = count(line)
		XCTAssertEqual(KarabinerLeaseOuterRuntime(identity: identity, detached: true,
			spawner: PosixLeaseInnerSpawner(executablePath: "/usr/bin/true"), guardianRegistration: nil, diagnostic: { _ in }).run(),
			LeaseWorkerExit.innerFailed.rawValue)
		XCTAssertEqual(count(line), before + 1)
	}

	/// The engine logs the worker's error output as a warning beside the session.
	func testAWorkerDiagnosticIsOneLineOfTheErrorOutput() {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		let saved = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 100)
		XCTAssertEqual(dup2(ends[1], STDERR_FILENO), STDERR_FILENO)
		writeLeaseWorkerDiagnostic("a fact")
		XCTAssertEqual(dup2(saved, STDERR_FILENO), STDERR_FILENO)
		Darwin.close(saved)
		Darwin.close(ends[1])
		var bytes = [UInt8](repeating: 0, count: 64)
		let length = Darwin.read(ends[0], &bytes, 64)
		Darwin.close(ends[0])
		XCTAssertEqual(String(decoding: bytes.prefix(max(0, length)), as: UTF8.self), "lease worker: a fact\n")
	}
}
