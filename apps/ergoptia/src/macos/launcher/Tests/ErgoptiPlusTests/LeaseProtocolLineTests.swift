// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseProtocolLineTests.swift

// ==============================================================================
// MODULE: Lease Protocol Line Tests
// DESCRIPTION:
// The words the keyboard session's processes exchange: each is read exactly or
// ends the session, and whatever ends it wins over the orders already received,
// so a keyboard is never left remapped by a process that lost its owner.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseProtocolLineTests: XCTestCase {
	private let token = "0123456789abcdef0123456789abcdef"

	// ===================================
	// ===== 1.1) Who starts a role ======
	// ===================================

	private func arguments(_ role: LeaseInvocationRole, _ changes: [Int: String] = [:]) -> [String] {
		var arguments = ["launcher", "", kCanonicalKarabinerCLIPath, "ergopti_mode_" + token, "ergopti_revoked_" + token]
		switch role {
		case .worker: arguments[1] = kKarabinerLeaseWorkerFlag; arguments += ["1", "5"]
		case .revoke: arguments[1] = kKarabinerLeaseRevokeFlag
		case .inner: arguments[1] = kKarabinerLeaseInnerFlag; arguments += ["5", "1", "2"]
		}
		for (index, value) in changes { arguments[index] = value }
		return arguments
	}

	func testEachRoleHasItsOwnFlagAndNumberOfArguments() {
		let roles: [LeaseInvocationRole] = [.worker, .revoke, .inner]
		XCTAssertEqual(Set([kKarabinerLeaseWorkerFlag, kKarabinerLeaseRevokeFlag, kKarabinerLeaseInnerFlag]).count, 3)
		for role in roles {
			for other in roles { XCTAssertEqual(LeaseIdentity.parse(arguments: arguments(other), role: role) != nil, role == other, "\(role) \(other)") }
			XCTAssertNil(LeaseIdentity.parse(arguments: arguments(role, [1: "--other"]), role: role), "\(role)")
			XCTAssertNil(LeaseIdentity.parse(arguments: arguments(role) + ["more"], role: role), "\(role)")
			XCTAssertNil(LeaseIdentity.parse(arguments: arguments(role).dropLast(), role: role), "\(role)")
		}
	}

	func testASessionIsNamedByOneTokenOnly() {
		func accepts(_ mode: String, _ revoked: String) -> Bool { LeaseIdentity.parse(arguments: arguments(.revoke, [3: mode, 4: revoked]), role: .revoke) != nil }
		XCTAssertTrue(accepts("ergopti_mode_" + token, "ergopti_revoked_" + token))
		let shorter = String(token.dropLast())
		var wrongTokens = ["", shorter, token + "0", token.uppercased()]
		for last in ["g", "`", "/", ":", "٤"] { wrongTokens.append(shorter + last) }
		for wrong in wrongTokens {
			XCTAssertFalse(accepts("ergopti_mode_" + wrong, "ergopti_revoked_" + wrong), wrong)
		}
		XCTAssertFalse(accepts("ergopti_mode_" + token, "ergopti_revoked_" + token.replacingOccurrences(of: "0", with: "1")))
		// A prefix of the same length is another variable, which may be the user's own.
		XCTAssertFalse(accepts("personal_mod_" + token, "ergopti_revoked_" + token))
		XCTAssertNil(LeaseIdentity.parse(arguments: arguments(.revoke, [2: kCanonicalKarabinerCLIPath + "\0"]), role: .revoke))
	}

	func testTheStartingModeAndTheHeartbeatAreBounded() {
		func worker(_ mode: String, _ heartbeat: String) -> [Double]? {
			LeaseIdentity.parse(arguments: arguments(.worker, [5: mode, 6: heartbeat]), role: .worker).map { [Double($0.initialMode), $0.heartbeatSeconds] }
		}
		func inner(_ heartbeat: String) -> Double? { LeaseIdentity.parse(arguments: arguments(.inner, [5: heartbeat]), role: .inner)?.heartbeatSeconds }
		XCTAssertEqual(worker("1", "0.5"), [1, 0.5])
		XCTAssertEqual(worker("2", "86400"), [2, 86400])
		for mode in ["0", "3", "", "01"] { XCTAssertNil(worker(mode, "5"), mode) }
		XCTAssertEqual(inner("0.5"), 0.5)
		XCTAssertEqual(inner("86400"), 86400)
		for heartbeat in ["0", "-1", "86400.5", "inf", "nan", "", "5s"] { XCTAssertNil(worker("1", heartbeat), heartbeat); XCTAssertNil(inner(heartbeat), heartbeat) }
		XCTAssertEqual(LeaseIdentity.parse(arguments: arguments(.revoke), role: .revoke)?.initialMode, 1)
		for (device, inode) in [("", "2"), ("1", ""), ("01", "2"), ("1", "02"), ("-1", "2"), ("1", "x")] {
			XCTAssertNil(LeaseIdentity.parse(arguments: arguments(.inner, [6: device, 7: inode]), role: .inner), "\(device) \(inode)")
		}
		XCTAssertNotNil(LeaseIdentity.parse(arguments: arguments(.inner, [6: "0", 7: "0"]), role: .inner))
		XCTAssertNil(validatedInnerLeaseIdentity(arguments: arguments(.inner), executablePath: "launcher") { _ in .init(device: "1", inode: "2") })
		XCTAssertNotNil(validatedInnerLeaseIdentity(arguments: arguments(.inner), executablePath: "/launcher") { _ in .init(device: "1", inode: "2") })
		XCTAssertNil(LeaseExecutableIdentity.capture(at: ""))
	}

	// ====================================
	// ===== 1.2) Lines from the pipe =====
	// ====================================

	private func decode(_ text: String, eof: Bool = false) -> LeaseLineFeed {
		var decoder = BoundedLeaseLineDecoder()
		return decoder.append(Array(text.utf8)[...], eof: eof)
	}

	func testALineIsReadOnceWholeAndBounded() {
		let longest = String(repeating: "a", count: 128)
		XCTAssertEqual(decode("one\ntwo\r\nthr"), .lines(["one", "two"]))
		XCTAssertEqual(decode("one\nthr", eof: true), .lines(["one", "thr"]))
		XCTAssertEqual(decode("thr\r", eof: true), .lines(["thr"]))
		XCTAssertEqual(decode("", eof: true), .lines([]))
		XCTAssertEqual(decode(longest + "\n"), .lines([longest]))
		XCTAssertEqual(decode(longest), .lines([]))
		XCTAssertEqual(decode(longest + "a"), .invalid)
		XCTAssertEqual(decode("a\rb\n"), .lines(["a\rb"]))
		XCTAssertEqual(decode("ab\u{1}\n"), .lines(["ab\u{1}"]), "only one kind of line end is removed")
		for wrong in ["\n", "\r\n", "a\0b\n"] { XCTAssertEqual(decode(wrong), .invalid, wrong.debugDescription) }
		XCTAssertEqual(decode("\r", eof: true), .invalid)
		let most = Array(repeating: "x", count: 32)
		XCTAssertEqual(decode(most.joined(separator: "\n") + "\n"), .lines(most))
		XCTAssertEqual(decode(most.joined(separator: "\n") + "\nx\n"), .invalid)
		XCTAssertEqual(decode(most.joined(separator: "\n"), eof: true), .lines(most))
		XCTAssertEqual(decode(most.joined(separator: "\n") + "\nx", eof: true), .invalid)
	}

	func testWhatIsLeftOfALineWaitsForItsEnd() {
		var decoder = BoundedLeaseLineDecoder()
		XCTAssertEqual(decoder.append(Array("PA".utf8)[...]), .lines([]))
		XCTAssertEqual(decoder.append(Array("USE\nST".utf8)[...]), .lines(["PAUSE"]))
		XCTAssertEqual(decoder.append([][...], eof: true), .lines(["ST"]))
		XCTAssertEqual(decoder.append(Array("OP\n".utf8)[...]), .lines(["OP"]), "an end empties it")
	}

	private func withPipe(_ body: (Int32, Int32) throws -> Void) rethrows {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		defer { Darwin.close(ends[0]) }
		XCTAssertGreaterThanOrEqual(fcntl(ends[0], F_SETFL, O_NONBLOCK), 0)
		try body(ends[0], ends[1])
	}

	func testAPipeGivesLinesThenItsEnd() {
		withPipe { input, output in
			var decoder = BoundedLeaseLineDecoder()
			func read(_ descriptor: Int32) -> String {
				switch readLeaseLines(from: descriptor, decoder: &decoder) {
				case .lines(let lines): return "lines " + lines.joined(separator: ",")
				case .eof(let lines): return "eof " + lines.joined(separator: ",")
				case .invalid: return "invalid"
				case .retry: return "retry"
				}
			}
			XCTAssertEqual(read(input), "retry", "nothing yet")
			XCTAssertTrue(writeLeaseLine("PAUSE", to: output))
			XCTAssertEqual(read(input), "lines PAUSE")
			XCTAssertEqual(Darwin.write(output, "STOP", 4), 4)
			XCTAssertEqual(read(input), "lines ")
			Darwin.close(output)
			XCTAssertEqual(read(input), "eof STOP")
			XCTAssertEqual(read(input), "eof ")
			XCTAssertEqual(read(-1), "invalid")
		}
		withPipe { input, output in
			var decoder = BoundedLeaseLineDecoder()
			XCTAssertEqual(Darwin.write(output, "\r", 1), 1)
			_ = readLeaseLines(from: input, decoder: &decoder)
			Darwin.close(output)
			guard case .invalid = readLeaseLines(from: input, decoder: &decoder) else { return XCTFail("an empty last line") }
		}
	}

	func testALineIsWrittenWholeOrReportedLost() {
		let previous = signal(SIGPIPE, SIG_IGN)
		defer { signal(SIGPIPE, previous) }
		withPipe { input, output in
			let long = String(repeating: "z", count: 300_000)
			let writer = DispatchQueue.global(), done = DispatchSemaphore(value: 0)
			var written = false
			writer.async { written = writeLeaseLine(long, to: output); done.signal() }
			var received = 0, buffer = [UInt8](repeating: 0, count: 65_536)
			let deadline = Date().addingTimeInterval(20)
			while received < long.utf8.count + 1, Date() < deadline {
				let count = Darwin.read(input, &buffer, buffer.count)
				if count > 0 { received += count } else { usleep(LauncherTimings.testFastPoll.microseconds) }
			}
			done.wait()
			XCTAssertTrue(written)
			XCTAssertEqual(received, long.utf8.count + 1)
			Darwin.close(output)
		}
		XCTAssertFalse(writeLeaseLine("PAUSE", to: -1))
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		Darwin.close(ends[0])
		XCTAssertFalse(writeLeaseLine("PAUSE", to: ends[1]), "nobody reads it")
		Darwin.close(ends[1])
		XCTAssertFalse(prepareInnerControlDescriptor(-1))
	}

	func testTheWordsOfAToolAreReadABoundedTimeEach() {
		func drain(_ answers: [Int], error: Int32 = EAGAIN) -> (String, Int) {
			var answers = answers, calls = 0
			let result = drainLeaseDiagnostics(from: 0) { _, _ in
				calls += 1
				let next = answers.isEmpty ? -1 : answers.removeFirst()
				if next < 0 { errno = next == -4 ? EINTR : error }
				return next < 0 ? -1 : next
			}
			switch result {
			case .progressed(let bytes): return ("progressed \(bytes)", calls)
			case .eof(let bytes): return ("eof \(bytes)", calls)
			case .wouldBlock: return ("wait", calls)
			case .failed(let code): return ("failed \(code)", calls)
			}
		}
		XCTAssertTrue(drain([]) == ("wait", 1))
		XCTAssertTrue(drain([], error: EWOULDBLOCK) == ("wait", 1))
		XCTAssertTrue(drain([5, 7]) == ("progressed 12", 3))
		XCTAssertTrue(drain([5, 0]) == ("eof 5", 2))
		XCTAssertTrue(drain([0]) == ("eof 0", 1))
		XCTAssertTrue(drain([-4, 5, -4]) == ("progressed 5", 4), "an interrupted read is read again")
		XCTAssertTrue(drain([5], error: EIO) == ("failed \(EIO)", 2))
		XCTAssertTrue(drain(Array(repeating: 1, count: 20)) == ("progressed 16", 16))
	}

	// ==============================
	// ===== 1.3) The two words =====
	// ==============================

	func testEveryOrderReadsBackAsItself() {
		let orders: [(LeaseInnerCommand, String)] = [(.activate(1), "ACTIVATE 1"), (.activate(2), "ACTIVATE 2"), (.setMode(1), "SET 1"), (.setMode(2), "SET 2"),
													 (.heartbeat(1, 7), "HEARTBEAT 1 7"), (.heartbeat(2, .max), "HEARTBEAT 2 4294967295"), (.stop, "STOP")]
		for (order, line) in orders { XCTAssertEqual(order.line, line); XCTAssertEqual(LeaseInnerCommand.parse(line: line), order) }
		let answers: [(LeaseInnerAcknowledgement, String)] = [(.ready(1), "READY 1"), (.ready(2), "READY 2"), (.transported(1), "TRANSPORTED 1"),
			(.transported(2), "TRANSPORTED 2"), (.heartbeat(1, 7), "HEARTBEAT 1 7"), (.heartbeat(2, 7), "HEARTBEAT 2 7"),
			(.heartbeatFailed(9), "HEARTBEAT_FAILED 9"), (.fenced, "FENCED"), (.failed(1), "FAILED 1"), (.failed(.max), "FAILED 2147483647")]
		for (answer, line) in answers { XCTAssertEqual(answer.line, line); XCTAssertEqual(LeaseInnerAcknowledgement.parse(line: line), answer) }
	}

	func testAWordThatIsNotExactIsNoWord() {
		for verb in ["ACTIVATE", "SET", "READY", "TRANSPORTED"] {
			for rest in ["", " ", " 0", " 3", " 1 1", " 01", "  1", " 1 "] {
				XCTAssertNil(LeaseInnerCommand.parse(line: verb + rest), verb + rest)
				XCTAssertNil(LeaseInnerAcknowledgement.parse(line: verb + rest), verb + rest)
			}
		}
		for rest in ["", " 1", " 1 0", " 1 01", " 1 -1", " 0 1", " 3 1", " 1 1 1", " 1 4294967296", " 1 "] {
			XCTAssertNil(LeaseInnerCommand.parse(line: "HEARTBEAT" + rest), rest)
			XCTAssertNil(LeaseInnerAcknowledgement.parse(line: "HEARTBEAT" + rest), rest)
		}
		for line in ["HEARTBEAT_FAILED", "HEARTBEAT_FAILED 0", "HEARTBEAT_FAILED 1 1", "FAILED", "FAILED 0", "FAILED -1", "FAILED 1 1", "FAILED x", "", " ", "stop",
					 "STOP ", "FENCED 1", "OTHER 1"] {
			XCTAssertNil(LeaseInnerAcknowledgement.parse(line: line), line)
			XCTAssertNil(LeaseInnerCommand.parse(line: line), line)
		}
		XCTAssertNil(LeaseInnerCommand.parse(line: "READY 1"))
		XCTAssertNil(LeaseInnerAcknowledgement.parse(line: "SET 1"))
	}

	func testABatchIsJudgedWholeAndStopComesFirst() {
		var asked = 0
		func judge(_ lines: [String], guardian: Bool = true) -> LeaseParentBatchDisposition { classifyLeaseParentBatch(lines) { asked += 1; return guardian } }
		XCTAssertEqual(judge(["PAUSE", "RESUME", "PING 12"]), .live)
		XCTAssertEqual(judge(["PAUSE"], guardian: false), .guardianLost)
		XCTAssertEqual(asked, 2)
		XCTAssertEqual(judge([], guardian: false), .live)
		for line in ["PING", "PING 0", "PING 01", "PING 1 1", "PONG 1", "pause", "ACTIVATE 1"] {
			XCTAssertEqual(judge([line], guardian: false), .malformed, line)
			XCTAssertEqual(judge(["PAUSE", line, "STOP"]), .stop, line)
		}
		XCTAssertEqual(asked, 2, "the guardian is asked for a good batch only")
	}

	func testAPollIsRepeatedOnlyWhenInterrupted() {
		func poll(_ answers: [(Int32, Int32)], retries: Int = 3) -> (Int32, Int) {
			var descriptor = pollfd(fd: 0, events: 0, revents: Int16(POLLHUP)), calls = 0
			let result = pollLeaseBoundary(&descriptor, maximumEINTRRetries: retries) { descriptor, timeout in
				XCTAssertEqual(timeout, 0)
				XCTAssertEqual(descriptor.revents, 0)
				let answer = answers[min(calls, answers.count - 1)]
				calls += 1
				errno = answer.1
				return answer.0
			}
			return (result, calls)
		}
		XCTAssertTrue(poll([(-1, EINTR)]) == (-1, 4))
		XCTAssertTrue(poll([(-1, EINTR), (1, 0)]) == (1, 2))
		XCTAssertTrue(poll([(-1, EBADF)]) == (-1, 1))
		XCTAssertTrue(poll([(-1, EINTR)], retries: 0) == (-1, 1))
		XCTAssertTrue(poll([(-1, EINTR)], retries: -5) == (-1, 1), "a negative limit is none")
	}

	// =====================================
	// ===== 1.4) The channel of orders ====
	// =====================================

	private func withChannel(uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
							 poller: @escaping LeaseDescriptorPolling = pollLeaseDescriptor, _ body: (SocketLeaseInnerChannel, Int32) -> Void) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		defer { Darwin.close(ends[0]) }
		body(SocketLeaseInnerChannel(descriptor: ends[0], uptime: uptime, poller: poller), ends[1])
	}
	private func write(_ lines: String..., to descriptor: Int32) { for line in lines { XCTAssertTrue(writeLeaseLine(line, to: descriptor)) } }

	func testOnlyTheLastWishedModeIsKept() {
		withChannel { channel, outer in
			write("ACTIVATE 1", "SET 2", "SET 1", "HEARTBEAT 1 3", "SET 2", to: outer)
			XCTAssertEqual(channel.nextEvent(timeout: 5), .command(.activate(1)))
			XCTAssertEqual(channel.nextEvent(timeout: 5), .command(.setMode(2)))
			XCTAssertEqual(channel.nextEvent(timeout: 0), .outerSilent)
			write("SET 1", "ACTIVATE 2", "STOP", "SET 2", to: outer)
			XCTAssertEqual(channel.pollInterruption(), .stop)
			XCTAssertEqual(channel.nextEvent(timeout: 5), .command(.stop))
			XCTAssertEqual(channel.nextEvent(timeout: 0), .outerSilent, "what came with the stop is dropped")
			Darwin.close(outer)
		}
	}

	func testTheAnswerIsOneLine() {
		withChannel { channel, outer in
			XCTAssertTrue(channel.send(.failed(3)))
			var bytes = [UInt8](repeating: 0, count: 64)
			let count = Darwin.read(outer, &bytes, 64)
			XCTAssertEqual(String(decoding: bytes.prefix(count), as: UTF8.self), "FAILED 3\n")
			Darwin.close(outer)
		}
	}

	func testAClosedOwnerWinsOverTheOrdersItSent() {
		withChannel { channel, outer in
			write("ACTIVATE 1", to: outer)
			Darwin.close(outer)
			XCTAssertEqual(channel.pollInterruption(), .peerClosed)
			XCTAssertEqual(channel.pollInterruption(), .peerClosed, "for good")
			XCTAssertEqual(channel.nextEvent(timeout: 5), .peerClosed)
		}
		withChannel { channel, outer in
			write("ACTIVATE 1", "SET 2", to: outer)
			XCTAssertEqual(channel.pollInterruption(), .none)
			Darwin.close(outer)
			XCTAssertEqual(channel.nextEvent(timeout: 5), .command(.activate(1)), "read before the loss")
			XCTAssertEqual(channel.nextEvent(timeout: 5), .command(.setMode(2)))
			XCTAssertEqual(channel.nextEvent(timeout: 5), .peerClosed)
		}
		withChannel { channel, outer in
			write("ACTIVATE 1", to: outer)
			XCTAssertEqual(channel.pollInterruption(), .none)
			Darwin.close(outer)
			XCTAssertEqual(channel.pollInterruption(), .peerClosed)
			XCTAssertEqual(channel.nextEvent(timeout: 5), .peerClosed, "an order not begun is dropped")
		}
	}

	func testAWordItDoesNotKnowEndsTheSession() {
		withChannel { channel, outer in
			write("ACTIVATE 1", "UNKNOWN", to: outer)
			XCTAssertEqual(channel.pollInterruption(), .malformed)
			XCTAssertEqual(channel.pollInterruption(), .malformed)
			XCTAssertEqual(channel.nextEvent(timeout: 5), .malformed)
			Darwin.close(outer)
		}
		withChannel { channel, outer in
			XCTAssertEqual(Darwin.write(outer, "\n", 1), 1)
			XCTAssertEqual(channel.nextEvent(timeout: 0), .malformed)
			Darwin.close(outer)
		}
	}

	func testTooManyOrdersAtOnceEndTheSession() {
		withChannel { channel, outer in
			for _ in 0..<32 { write("ACTIVATE 1", to: outer) }
			XCTAssertEqual(channel.pollInterruption(), .none)
			write("ACTIVATE 1", to: outer)
			XCTAssertEqual(channel.pollInterruption(), .malformed)
			Darwin.close(outer)
		}
	}

	/// The kernel's answers, one at a time, where a real socket cannot be made to give them.
	func testAFailedWaitEndsTheSessionAndAnInterruptedOneDoesNot() {
		var answers: [(Int32, Int16, Int32)] = []
		let poller: LeaseDescriptorPolling = { descriptor, timeout in
			guard !answers.isEmpty else { return pollLeaseDescriptor(&descriptor, timeout) }
			let answer = answers.removeFirst()
			descriptor.revents = answer.1
			errno = answer.2
			return answer.0
		}
		func outcome(_ given: [(Int32, Int16, Int32)], sent: String? = "ACTIVATE 1") -> LeaseCLIInterruption {
			var result = LeaseCLIInterruption.none
			withChannel(poller: poller) { channel, outer in
				if let sent { write(sent, to: outer) }
				answers = given
				result = channel.pollInterruption()
				answers = []
				Darwin.close(outer)
			}
			return result
		}
		let ready = Int16(POLLIN)
		XCTAssertEqual(outcome([(-1, 0, EINTR)]), .none)
		XCTAssertEqual(outcome([(-1, 0, EBADF)]), .malformed)
		XCTAssertEqual(outcome([(0, Int16(POLLHUP), 0)]), .none, "nothing is ready")
		for terminal in [POLLHUP, POLLERR, POLLNVAL] {
			XCTAssertEqual(outcome([(1, ready | Int16(terminal), 0)]), .peerClosed)
			XCTAssertEqual(outcome([(1, ready, 0), (1, Int16(terminal), 0)]), .peerClosed, "gone while its order was read")
		}
		XCTAssertEqual(outcome([(1, ready, 0), (0, Int16(POLLHUP), 0)]), .none)
		XCTAssertEqual(outcome([(1, ready, 0), (-1, 0, EBADF)]), .malformed)
		XCTAssertEqual(outcome([(1, ready, 0), (1, ready, 0)], sent: "STOP"), .stop)
	}

	func testTheSilenceOfTheOwnerIsMeasuredFromTheLastEvent() {
		var clock: TimeInterval = 0, waits: [Int32] = []
		withChannel(uptime: { clock }, poller: { descriptor, timeout in
			waits.append(timeout)
			clock += Double(timeout) / 1000
			descriptor.revents = 0
			return 0
		}) { channel, outer in
			XCTAssertEqual(channel.nextEvent(timeout: 1.5004), .outerSilent)
			XCTAssertEqual(waits, [1501, 0], "rounded up, then once more without waiting")
			waits = []
			XCTAssertEqual(channel.nextEvent(timeout: 0), .outerSilent)
			XCTAssertEqual(waits, [0])
			waits = []
			XCTAssertEqual(channel.nextEvent(timeout: 3_000_000), .outerSilent)
			XCTAssertEqual(waits.count, 3, "a longer wait is made in several")
			XCTAssertEqual(waits.first, Int32.max)
			XCTAssertEqual(waits.last, 0)
			Darwin.close(outer)
		}
	}
}
