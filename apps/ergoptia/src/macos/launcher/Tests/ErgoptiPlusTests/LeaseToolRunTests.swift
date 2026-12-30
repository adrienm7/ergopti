// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseToolRunTests.swift

// ==============================================================================
// MODULE: Lease Tool Run Tests
// DESCRIPTION:
// The keyboard tool a session runs for each change, with a script in its place:
// what it receives, what counts as a success, and that it is ended and collected
// whatever it does. Then how a session is revoked, and what each order answers.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseToolRunTests: XCTestCase {
	private var folder: URL!
	private let token = "0123456789abcdef0123456789abcdef"

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("a tool " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func identity(_ tool: String = kCanonicalKarabinerCLIPath) -> LeaseIdentity {
		LeaseIdentity(cliPath: tool, token: token, modeName: "ergopti_mode_" + token, revokedName: "ergopti_revoked_" + token, initialMode: 1, heartbeatSeconds: 5)
	}
	private func tool(_ script: String) throws -> String {
		let path = folder.appendingPathComponent("tool " + UUID().uuidString).path
		try ("#!/bin/sh\n" + script + "\n").write(toFile: path, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(path, 0o755), 0)
		return path
	}
	private func run(_ script: String, _ payload: String = "{}", timeout: TimeInterval = 20, closing: [Int32] = [],
					 _ interruption: @escaping () -> LeaseCLIInterruption = { .none }) throws -> LeaseCLIResult {
		let files = steadyOpenFileCount()
		let result = PosixLeaseCLIExecutor().execute(cliPath: try tool(script), payload: payload, timeout: timeout, interruption: interruption, closingDescriptors: closing)
		var status: Int32 = 0
		XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, "no child is left: \(script)")
		XCTAssertEqual(openFileCount(), files, script)
		return result
	}

	// ===============================
	// ===== 1.1) One run of it ======
	// ===============================

	func testTheToolGetsThePayloadAloneAndNothingToRead() throws {
		let seen = folder.appendingPathComponent("seen")
		XCTAssertEqual(setenv("ERGOPTI_TEST_SEEN", seen.path, 1), 0)
		defer { unsetenv("ERGOPTI_TEST_SEEN") }
		let result = try run("read line; printf '%s|' \"$#\" \"$@\" \"$line\" > \"$ERGOPTI_TEST_SEEN\"", "{\"a b\":1}")
		XCTAssertEqual(result, .success)
		XCTAssertEqual(try String(contentsOf: seen, encoding: .utf8), "2|--set-variables|{\"a b\":1}||")
	}

	func testTheToolInheritsNoPrivateFile() throws {
		let source = Darwin.open("/dev/null", O_RDONLY)
		defer { Darwin.close(source) }
		let kept = fcntl(source, F_DUPFD, 40), closed = fcntl(source, F_DUPFD, 40)
		defer { Darwin.close(kept); Darwin.close(closed) }
		func open(_ descriptor: Int32, closing: [Int32]) throws -> Bool { try run("[ -e /dev/fd/\(descriptor) ] || exit 9", closing: closing) == .success }
		XCTAssertTrue(try open(closed, closing: []))
		XCTAssertFalse(try open(closed, closing: [closed]))
		XCTAssertTrue(try open(kept, closing: [closed]))
		XCTAssertEqual(try run("exit 0", closing: [0, 1, 2]), .success, "its own three are never closed")
	}

	func testOnlyASilentCleanEndIsASuccess() throws {
		XCTAssertEqual(try run("exit 0"), .success)
		XCTAssertEqual(try run("exit 1"), .failed(1))
		XCTAssertEqual(try run("exit 255"), .failed(255))
		XCTAssertEqual(try run("kill -9 $$"), .failed(128 + 9))
		XCTAssertEqual(try run("kill -HUP $$; exit 0"), .failed(128 + 1))
		XCTAssertEqual(try run("echo word"), .diagnosticOutput)
		XCTAssertEqual(try run("echo word >&2; exit 3"), .diagnosticOutput, "a word tells more than the status")
		XCTAssertEqual(try run("printf x; sleep 0.2"), .diagnosticOutput)
		XCTAssertEqual(PosixLeaseCLIExecutor().execute(cliPath: folder.path + "/absent", payload: "{}", timeout: 5, interruption: { .none }), .spawnFailed(ENOENT))
	}

	func testAToolThatDoesNotEndIsEnded() throws {
		for script in ["exec sleep 60", "trap '' TERM; while :; do sleep 0.05; done"] {
			let started = ProcessInfo.processInfo.systemUptime
			XCTAssertEqual(try run(script, timeout: 0.3), .timedOut, script)
			let elapsed = ProcessInfo.processInfo.systemUptime - started
			XCTAssertGreaterThanOrEqual(elapsed, 0.3)
			XCTAssertLessThan(elapsed, 15)
		}
		XCTAssertEqual(try run("while :; do echo x; done", timeout: 0.3), .timedOut, "however much it says")
	}

	func testAnOrderToStopEndsTheToolOrKeepsItFromStarting() throws {
		let mark = folder.appendingPathComponent("mark").path
		for interruption in [LeaseCLIInterruption.stop, .peerClosed, .malformed] {
			XCTAssertEqual(try run("echo > '\(mark)'") { interruption }, .interrupted(interruption))
			XCTAssertFalse(FileManager.default.fileExists(atPath: mark))
			var asked = 0
			XCTAssertEqual(try run("exec sleep 60") { asked += 1; return asked < 3 ? .none : interruption }, .interrupted(interruption))
		}
		// It ended well, but the owner left meanwhile.
		XCTAssertEqual(try run("echo > '\(mark)'") { FileManager.default.fileExists(atPath: mark) ? .peerClosed : .none }, .interrupted(.peerClosed))
	}

	func testTheToolsOwnChildThatKeepsTheOutputIsNotASuccess() throws {
		XCTAssertEqual(try run("sleep 3 & exit 0"), .diagnosticReadFailed(EAGAIN))
	}

	// ==================================
	// ===== 1.2) Revoking a session ====
	// ==================================

	private final class Tool: LeaseCLIExecuting, LeaseCLIExecutingWithDescriptorClosure {
		var answers: [LeaseCLIResult]
		var payloads: [String] = [], timeouts: [TimeInterval] = [], closed: [[Int32]] = []
		var during: (() -> Void)?
		init(_ answers: [LeaseCLIResult]) { self.answers = answers }
		func execute(cliPath: String, payload: String, timeout: TimeInterval, interruption: () -> LeaseCLIInterruption) -> LeaseCLIResult {
			execute(cliPath: cliPath, payload: payload, timeout: timeout, interruption: interruption, closingDescriptors: [])
		}
		func execute(cliPath: String, payload: String, timeout: TimeInterval, interruption: () -> LeaseCLIInterruption, closingDescriptors: [Int32]) -> LeaseCLIResult {
			payloads.append(payload); timeouts.append(timeout); closed.append(closingDescriptors)
			during?()
			return answers.count > 1 ? answers.removeFirst() : answers[0]
		}
	}

	private func fence(_ tool: Tool, budget: Int? = nil, closing: [Int32] = [], tick: TimeInterval = 0) -> (done: Bool, pauses: [useconds_t], reported: [LeaseCLIResult]) {
		var clock: TimeInterval = 0, pauses: [useconds_t] = [], reported: [LeaseCLIResult] = []
		let done = transportLeaseFenceUntilRepeatedSuccess(identity: identity(), cliPath: "/tool", executor: tool, cliTimeout: 1.5, fenceConfirmationGrace: 0.25,
			uptime: { clock += tick; return clock }, sleep: { pauses.append($0); clock += Double($0) / 1_000_000 },
			maximumConsecutiveSpawnFailures: budget, reportFirstFailure: { reported.append($0) }, closingDescriptors: closing)
		return (done, pauses, reported)
	}
	private let revocation = "{\"ergopti_mode_0123456789abcdef0123456789abcdef\":0,\"ergopti_revoked_0123456789abcdef0123456789abcdef\":1}"

	func testASessionIsRevokedTwiceAMomentApart() {
		let tool = Tool([.success])
		let result = fence(tool, closing: [9])
		XCTAssertTrue(result.done)
		XCTAssertEqual(result.pauses, [250_000])
		XCTAssertEqual(result.reported, [])
		XCTAssertEqual(tool.payloads, [revocation, revocation])
		XCTAssertEqual(tool.timeouts, [1.5, 1.5])
		XCTAssertEqual(tool.closed, [[9], [9]])
		XCTAssertEqual(fence(Tool([.success]), tick: 0.25).pauses, [], "the moment had passed already")
	}

	func testAFailureStartsTheProofAgainAndIsSaidOnce() {
		let failures: [LeaseCLIResult] = [.failed(1), .timedOut, .diagnosticOutput, .spawnFailed(2), .failed(3), .failed(4)]
		let result = fence(Tool([.success] + failures + [.success]))
		XCTAssertTrue(result.done)
		XCTAssertEqual(result.reported, [.failed(1)])
		XCTAssertEqual(result.pauses, [250_000, 50_000, 100_000, 250_000, 1_000_000, 1_000_000, 1_000_000, 250_000])
		XCTAssertEqual(fence(Tool([.failed(1), .success, .failed(1), .success])).pauses, [50_000, 250_000, 50_000, 250_000], "a success resets the waiting")
	}

	func testAToolThatNeverStartsIsGivenUpWithinItsBudget() {
		let gone = Tool([.spawnFailed(ENOENT)])
		let result = fence(gone, budget: 3)
		XCTAssertFalse(result.done)
		XCTAssertEqual(gone.payloads.count, 3)
		XCTAssertEqual(result.pauses, [50_000, 100_000])
		// Only failures in a row count, and another failure is not one of them.
		XCTAssertTrue(fence(Tool([.spawnFailed(2), .spawnFailed(2), .failed(1), .spawnFailed(2), .spawnFailed(2), .success, .spawnFailed(2), .spawnFailed(2), .success]), budget: 3).done)
		XCTAssertFalse(fence(Tool([.spawnFailed(2)]), budget: 1).done)
	}

	// ==================================
	// ===== 1.3) What each order does ==
	// ==================================

	private final class Channel: LeaseInnerChannel {
		var events: [LeaseInnerChannelEvent], sent: [LeaseInnerAcknowledgement] = [], timeouts: [TimeInterval] = []
		var listens = true, interruption = LeaseCLIInterruption.none
		init(_ events: [LeaseInnerChannelEvent]) { self.events = events }
		func nextEvent(timeout: TimeInterval) -> LeaseInnerChannelEvent { timeouts.append(timeout); return events.isEmpty ? .peerClosed : events.removeFirst() }
		func pollInterruption() -> LeaseCLIInterruption { interruption }
		func send(_ acknowledgement: LeaseInnerAcknowledgement) -> Bool { sent.append(acknowledgement); return listens }
	}
	/// - Returns: The exit code, the answers and how many times the tool ran before the two revocations.
	private func session(_ events: [LeaseInnerChannelEvent], _ answers: [LeaseCLIResult] = [.success], listens: Bool = true) -> (Int32, [LeaseInnerAcknowledgement], [String]) {
		let channel = Channel(events), tool = Tool(answers + (answers == [.success] ? [] : [.success]))
		channel.listens = listens
		let code = KarabinerLeaseInnerRuntime(identity: identity(), channel: channel, executor: tool, sleep: { _ in }).run()
		XCTAssertEqual(Array(tool.payloads.suffix(2)), [revocation, revocation], "every end revokes the session")
		XCTAssertEqual(Set(channel.timeouts), [5 + 2.5 + 10])
		return (code, channel.sent, tool.payloads.dropLast(2).map { $0.replacingOccurrences(of: "\"ergopti_mode_\(token)\"", with: "mode") })
	}

	func testEachOrderWritesItsModeAndIsAnswered() {
		XCTAssertTrue(session([.command(.activate(1)), .command(.setMode(2)), .command(.setMode(1)), .command(.heartbeat(1, 8)), .command(.stop)])
			== (0, [.ready(1), .transported(2), .transported(1), .heartbeat(1, 8), .fenced], ["{mode:1}", "{mode:2}", "{mode:1}", "{mode:1}"]))
		XCTAssertTrue(session([.peerClosed]) == (0, [], []))
		XCTAssertTrue(session([.outerSilent]) == (0, [], []))
		XCTAssertTrue(session([.malformed]) == (74, [.failed(74)], []))
	}

	func testAFailedOrderEndsTheSessionWithItsOwnCode() {
		for failure in [LeaseCLIResult.failed(1), .timedOut, .spawnFailed(2), .diagnosticOutput, .diagnosticReadFailed(5)] {
			for (order, code) in [(LeaseInnerCommand.activate(1), 70), (.setMode(2), 71), (.setMode(1), 72)] as [(LeaseInnerCommand, Int32)] {
				let result = session([.command(order)], [failure])
				XCTAssertEqual(result.0, code, "\(failure) \(order)")
				XCTAssertEqual(result.1, [.failed(code)])
			}
			// A heartbeat that failed is said, and the session goes on.
			let beat = session([.command(.heartbeat(2, 4)), .command(.stop)], [failure])
			XCTAssertEqual(beat.0, 0)
			XCTAssertEqual(beat.1, [.heartbeatFailed(4), .fenced])
		}
	}

	func testAnOrderInterruptedEndsAsWhatInterruptedIt() {
		func interrupted(_ by: LeaseCLIInterruption) -> (Int32, [LeaseInnerAcknowledgement]) { let result = session([.command(.setMode(2))], [.interrupted(by)]); return (result.0, result.1) }
		XCTAssertTrue(interrupted(.stop) == (0, [.fenced]))
		XCTAssertTrue(interrupted(.peerClosed) == (0, []))
		XCTAssertTrue(interrupted(.malformed) == (74, [.failed(74)]))
		XCTAssertTrue(interrupted(.none) == (0, []), "and the next event is waited for")
	}

	func testAnAnswerNobodyReadsEndsTheSession() {
		XCTAssertEqual(session([.command(.activate(1)), .command(.setMode(2))], listens: false).0, 0)
		XCTAssertEqual(session([.command(.activate(1)), .command(.setMode(2))], listens: false).2, ["{mode:1}"])
		XCTAssertEqual(session([.command(.heartbeat(1, 1)), .command(.setMode(2))], [.failed(1)], listens: false).2, ["{mode:1}"])
	}

	func testASessionThatCannotBeRevokedSaysSo() {
		let channel = Channel([.command(.stop)]), tool = Tool([.spawnFailed(ENOENT)])
		XCTAssertEqual(KarabinerLeaseInnerRuntime(identity: identity(), channel: channel, executor: tool, sleep: { _ in }).run(), 73)
		XCTAssertEqual(channel.sent, [.failed(73)])
		XCTAssertEqual(tool.payloads.count, 3)
	}

	// =======================================
	// ===== 1.4) The driver's side of it ====
	// =======================================

	private func machine(_ mode: Int = 1, ready: Bool = true) -> LeaseOuterStateMachine {
		var machine = LeaseOuterStateMachine(initialMode: mode)
		XCTAssertEqual(machine.start(), [.send(.activate(mode))])
		if ready { XCTAssertEqual(machine.receiveInner(.ready(mode)), [.publish("READY")]) }
		return machine
	}

	func testOneOrderAtATimeAndTheLastWishWins() {
		var machine = machine()
		XCTAssertEqual(machine.receiveParent(line: "RESUME"), [.publishLive("RESUMED")], "already so")
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [.send(.setMode(2))])
		XCTAssertEqual(machine.receiveParent(line: "RESUME"), [])
		XCTAssertEqual(machine.receiveInner(.transported(2)), [.publish("PAUSED"), .send(.setMode(1))])
		XCTAssertEqual(machine.receiveInner(.transported(1)), [.publish("RESUMED")])
		XCTAssertEqual(machine.receiveParent(line: "PING 7"), [.send(.heartbeat(1, 7))])
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [])
		XCTAssertEqual(machine.receiveInner(.heartbeat(1, 7)), [.publish("PONG 7"), .send(.setMode(2))])
		XCTAssertEqual(machine.receiveInner(.transported(2)), [.publish("PAUSED")])
		XCTAssertEqual(machine.receiveParent(line: "PAUSE"), [.publishLive("PAUSED")])
		XCTAssertEqual(machine.receiveParent(line: "PING 8"), [.send(.heartbeat(2, 8))])
		XCTAssertEqual(machine.receiveInner(.heartbeatFailed(8)), [.publish("PING_FAILED 8")])
		XCTAssertNil(machine.inFlight)
	}

	func testAnAnswerToAnotherOrderReplacesTheProcess() {
		let ready = machine(), waiting = machine(ready: false)
		var paused = machine(), beating = machine()
		_ = paused.receiveParent(line: "PAUSE")
		_ = beating.receiveParent(line: "PING 7")
		let wrong: [(LeaseOuterStateMachine, [LeaseInnerAcknowledgement])] = [
			(ready, [.ready(1), .transported(1), .heartbeat(1, 1), .fenced]), (waiting, [.ready(2), .transported(1), .fenced]),
			(paused, [.transported(1), .ready(2), .heartbeatFailed(1)]), (beating, [.heartbeat(2, 7), .heartbeat(1, 8), .heartbeatFailed(8), .transported(1)]),
		]
		for (state, answers) in wrong {
			for answer in answers {
				var state = state
				XCTAssertEqual(state.receiveInner(answer), [.fenceAndFinish(73, false)], "\(answer)")
				XCTAssertTrue(state.stopping)
				XCTAssertEqual(state.receiveParent(line: "PAUSE"), [], "too late")
				XCTAssertEqual(state.receiveInner(.ready(1)), [])
				XCTAssertEqual(state.receiveInner(.fenced), [.finish(73)])
			}
		}
		var failed = machine(ready: false)
		XCTAssertEqual(failed.receiveInner(.failed(70)), [.fenceAndFinish(70, false)])
		XCTAssertEqual(failed.receiveInner(.fenced), [.finish(70)])
	}

	func testEachWayToEndIsAnsweredOnce() {
		var asked = machine()
		XCTAssertEqual(asked.receiveParent(line: "STOP"), [.send(.stop)])
		XCTAssertEqual(asked.receiveParent(line: "STOP"), [])
		XCTAssertEqual(asked.receiveInner(.fenced), [.publish("STOPPED"), .finish(0)])
		var gone = machine()
		XCTAssertEqual(gone.receiveParentEOF(), [.send(.stop)])
		XCTAssertEqual(gone.receiveInner(.fenced), [.finish(0)], "nobody is left to read an answer")
		var both = machine()
		_ = both.receiveParent(line: "STOP")
		XCTAssertEqual(both.receiveParentEOF(), [])
		XCTAssertEqual(both.receiveInner(.fenced), [.finish(0)])
		for line in ["", "pause", "PING", "PING 0", "PING 1 1", "PING  1", "STOP "] {
			var wrong = machine()
			XCTAssertEqual(wrong.receiveParent(line: line), [.send(.stop)], line)
			XCTAssertEqual(wrong.receiveInner(.fenced), [.finish(74)], line)
		}
		var early = machine(ready: false)
		XCTAssertEqual(early.receiveParent(line: "PING 1"), [.send(.stop)], "before the session is ready")
		XCTAssertEqual(early.receiveInner(.fenced), [.finish(74)])
	}

	func testALostProcessIsReplacedAndTheAnswerDependsOnWhoAsked() {
		var idle = machine()
		XCTAssertEqual(idle.innerLost(), [.fenceAndFinish(73, false)])
		var stopped = machine()
		_ = stopped.receiveParent(line: "STOP")
		XCTAssertEqual(stopped.innerLost(), [.fenceAndFinish(0, true)])
		_ = stopped.receiveParentEOF()
		XCTAssertEqual(stopped.innerLost(), [.fenceAndFinish(0, false)])
		var gone = machine()
		_ = gone.receiveParentEOF()
		XCTAssertEqual(gone.innerLost(), [.fenceAndFinish(0, false)])
		var wrong = machine()
		_ = wrong.receiveParent(line: "nonsense")
		XCTAssertEqual(wrong.innerLost(), [.fenceAndFinish(74, false)])
	}

	func testAnOrderHasItsOwnTimeToBeAnswered() {
		var deadline = LeasePrivateCommandDeadline()
		XCTAssertFalse(deadline.isExpired(at: 1e9))
		deadline.arm(for: .setMode(1), now: 100)
		XCTAssertFalse(deadline.isExpired(at: 102.4))
		XCTAssertTrue(deadline.isExpired(at: 102.5))
		deadline.arm(for: .stop, now: 100)
		XCTAssertFalse(deadline.isExpired(at: 103.7))
		XCTAssertTrue(deadline.isExpired(at: 103.75))
		deadline.clear()
		XCTAssertFalse(deadline.isExpired(at: 1e9))
	}
}
