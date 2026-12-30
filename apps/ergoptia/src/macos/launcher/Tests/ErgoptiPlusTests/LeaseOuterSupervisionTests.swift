// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseOuterSupervisionTests.swift

// ==============================================================================
// MODULE: Lease Outer Supervision Tests
// DESCRIPTION:
// The process between the engine and the one that holds the remapping. The other
// process is a real script that answers as each test wants; the pipes are real.
// Each way a session can be lost must revoke it, say why once, and leave neither
// a process nor a file behind.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

private final class PlayedGuardian: LeaseGuardianRegistering {
	var arms = true, present = true, allowsLive = true
	private(set) var calls: [String] = [], open = 0
	var childCloseDescriptors: [Int32] = []
	func arm() -> Bool { calls.append("arm"); return arms }
	func guardianStillPresent() -> Bool { present }
	func beginLiveTransport() -> Bool { guard allowsLive else { return false }; open += 1; return true }
	func endLiveTransport() { open -= 1 }
	func cancelBeforeActivation() { calls.append("cancel") }
	func retireAfterFence() { calls.append("retire") }
	func closePreservingAbandonment() { calls.append("close") }
}
/// Starts nothing.
private struct NoInner: LeaseInnerSpawning { func spawn(identity: LeaseIdentity) -> SpawnedLeaseInner? { nil } }

final class LeaseOuterSupervisionTests: XCTestCase {
	private let token = "0123456789abcdef0123456789abcdef"
	private let success = LeaseWorkerExit.success.rawValue, failed = LeaseWorkerExit.innerFailed.rawValue
	private var folder: URL!, files = 0
	private var guardian = PlayedGuardian(), fences = RecordedFences()
	private var orders: [Int32] = [], answers: [Int32] = []
	private let lock = NSLock()
	private var said: [String] = []
	private var clock: TimeInterval = 100
	/// What the script answers to each order; an order that is not here is left without an answer.
	private var script: [String: String] = [:]

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("an outer " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		files = steadyOpenFileCount()
		renew()
	}
	override func tearDownWithError() throws {
		closePipes()
		assertOpenFiles(comeBackTo: files, "every file is closed")
		var status: Int32 = 0
		XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, "every process is collected")
		try FileManager.default.removeItem(at: folder)
	}
	private func closePipes() { (orders + answers).filter { $0 >= 0 }.forEach { Darwin.close($0) }; orders = []; answers = [] }
	private func renew() {
		closePipes()
		orders = [-1, -1]; answers = [-1, -1]
		XCTAssertEqual(pipe(&orders), 0)
		XCTAssertEqual(pipe(&answers), 0)
		// The engine's own ends belong to no process the session starts.
		for descriptor in orders + answers { XCTAssertEqual(fcntl(descriptor, F_SETFD, FD_CLOEXEC), 0) }
		guardian = PlayedGuardian(); fences = RecordedFences(); said = []
		try? FileManager.default.removeItem(at: folder.appendingPathComponent("heard"))
		script = ["ACTIVATE 1": "echo READY 1 >&3", "ACTIVATE 2": "echo READY 2 >&3", "SET 1": "echo TRANSPORTED 1 >&3",
				  "SET 2": "echo TRANSPORTED 2 >&3", "HEARTBEAT 1 7": "echo HEARTBEAT 1 7 >&3", "STOP": "echo FENCED >&3; exit 0"]
	}
	private var identity: LeaseIdentity {
		LeaseIdentity(cliPath: "/a tool", token: token, modeName: "ergopti_mode_" + token, revokedName: "ergopti_revoked_" + token,
			initialMode: kLeaseModeActive, heartbeatSeconds: 5)
	}
	private var diagnostics: [String] { lock.lock(); defer { lock.unlock() }; return said }
	private var heard: [String] {
		((try? String(contentsOf: folder.appendingPathComponent("heard"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
	}

	private func outer(detached: Bool = false, spawner: LeaseInnerSpawning? = nil, poller: LeasePolling? = nil,
		boundary: @escaping LeaseDescriptorPolling = pollLeaseDescriptor, before: @escaping () -> Void = {}) throws -> KarabinerLeaseOuterRuntime {
		let cases = script.map { "'\($0)') \($1);;" }.joined(separator: "\n")
		let text = "#!/bin/sh\ncd \"$(dirname \"$0\")\"\nwhile read -r line <&3; do echo \"$line\" >> heard; case \"$line\" in\n\(cases)\nesac; done\n"
		let program = folder.appendingPathComponent("launcher").path
		try text.write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return KarabinerLeaseOuterRuntime(identity: identity, detached: detached, spawner: spawner ?? PosixLeaseInnerSpawner(executablePath: program),
			guardianRegistration: detached ? nil : guardian, recoveryExecutor: fences, parentInputDescriptor: orders[0], parentOutputDescriptor: answers[1],
			poller: poller ?? { descriptors, timeout in descriptors.withUnsafeMutableBufferPointer { Darwin.poll($0.baseAddress!, nfds_t($0.count), timeout) } },
			boundaryPoller: boundary, beforeLiveAcknowledgementPublish: before,
			diagnostic: { text in self.lock.lock(); self.said.append(text); self.lock.unlock() },
			diagnosticClock: { self.lock.lock(); defer { self.lock.unlock() }; return self.clock })
	}
	/// Runs a session on another thread; `talk` plays the engine.
	private func run(_ outer: KarabinerLeaseOuterRuntime, line: UInt = #line, _ talk: () -> Void = {}) -> Int32? {
		var status: Int32?
		let ended = DispatchSemaphore(value: 0)
		DispatchQueue.global(qos: .userInitiated).async { status = outer.run(); ended.signal() }
		talk()
		guard ended.wait(timeout: .now() + 30) == .success else { XCTFail("the session never ended", line: line); return nil }
		return status
	}
	private func say(_ text: String) { XCTAssertTrue(writeLeaseLine(text, to: orders[1])) }
	/// The next line the engine receives, or nil after a bounded time.
	private func next() -> String? {
		var line: [UInt8] = [], byte: UInt8 = 0
		while true {
			var item = pollfd(fd: answers[0], events: Int16(POLLIN), revents: 0)
			guard Darwin.poll(&item, 1, 20_000) > 0, Darwin.read(answers[0], &byte, 1) == 1 else { return nil }
			if byte == 10 { return String(decoding: line, as: UTF8.self) }
			line.append(byte)
		}
	}
	private func hangUp() { Darwin.close(orders[1]); orders[1] = -1 }
	/// One line of the journal for a session that was lost.
	private func lost(_ reason: String, _ exit: Int32? = nil, last: String = "last private command ACTIVATE 1 sent 0.00 s earlier, unanswered") -> String {
		"lease lost (exit \(exit ?? failed)): \(reason); \(last)."
	}

	func testASessionAnswersEachOrderUntilItsStop() throws {
		script["HEARTBEAT 1 8"] = "echo HEARTBEAT_FAILED 8 >&3"
		let status = run(try outer()) {
			XCTAssertEqual(next(), "READY")
			for (order, answer) in [("PAUSE", "PAUSED"), ("PAUSE", "PAUSED"), ("RESUME", "RESUMED"), ("PING 7", "PONG 7"), ("PING 8", "PING_FAILED 8"), ("STOP", "STOPPED")] {
				say(order)
				XCTAssertEqual(next(), answer, order)
			}
		}
		XCTAssertEqual(status, success)
		XCTAssertEqual(heard, ["ACTIVATE 1", "SET 2", "SET 1", "HEARTBEAT 1 7", "HEARTBEAT 1 8", "STOP"])
		XCTAssertEqual(guardian.calls, ["arm", "retire", "close"])
		XCTAssertEqual(guardian.open, 0, "each live write gave its turn back")
		XCTAssertEqual(diagnostics, [])
		XCTAssertEqual(fences.calls, [])
	}

	func testTheEngineThatHangsUpEndsTheSession() throws {
		XCTAssertEqual(run(try outer()) { XCTAssertEqual(next(), "READY"); hangUp() }, success)
		XCTAssertEqual(diagnostics, ["Hammerspoon closed its input without STOP; last private command ACTIVATE 1 sent 0.00 s earlier, answered."])
		XCTAssertEqual(heard, ["ACTIVATE 1", "STOP"])
		renew()
		XCTAssertEqual(run(try outer()) { XCTAssertEqual(next(), "READY"); say("STOP"); LeaseGuardianFixture.until("asked") { heard.contains("STOP") }; hangUp() }, success)
		XCTAssertEqual(diagnostics, [], "a stop says enough")
	}

	func testAnOrderItDoesNotKnowEndsTheSession() throws {
		for text in ["PAUSED", "PING x"] {
			renew()
			let status = run(try outer()) { XCTAssertEqual(next(), "READY"); say(text) }
			XCTAssertEqual(status, LeaseWorkerExit.malformedProtocol.rawValue, text)
			XCTAssertEqual(heard, ["ACTIVATE 1", "STOP"])
		}
		renew()
		let status = run(try outer()) {
			XCTAssertEqual(next(), "READY")
			let long = [UInt8](repeating: 65, count: 300)
			XCTAssertEqual(Darwin.write(orders[1], long, long.count), long.count)
		}
		XCTAssertEqual(status, LeaseWorkerExit.malformedProtocol.rawValue, "a line without end")
	}

	func testNothingStartsWithoutAGuardianOrAnInner() throws {
		guardian.arms = false
		XCTAssertEqual(run(try outer()), LeaseWorkerExit.guardianUnavailable.rawValue)
		XCTAssertEqual(guardian.calls, ["arm"])
		renew()
		XCTAssertEqual(run(try outer(spawner: NoInner())), LeaseWorkerExit.innerSpawnFailed.rawValue)
		XCTAssertEqual(guardian.calls, ["arm", "cancel", "close"])
		XCTAssertEqual(heard, [])
	}

	func testAnInnerThatCannotCloseTheGuardiansFilesIsNotStarted() throws {
		/// Starts a real inner, but cannot be told which files it must not inherit.
		struct Plain: LeaseInnerSpawning {
			let path: String
			func spawn(identity: LeaseIdentity) -> SpawnedLeaseInner? { PosixLeaseInnerSpawner(executablePath: path).spawn(identity: identity) }
		}
		let plain = Plain(path: folder.appendingPathComponent("launcher").path)
		guardian.childCloseDescriptors = [40]
		XCTAssertEqual(run(try outer(spawner: plain)), LeaseWorkerExit.innerSpawnFailed.rawValue)
		renew()
		XCTAssertEqual(run(try outer(spawner: plain)) { XCTAssertEqual(next(), "READY"); say("STOP") }, success)
	}

	func testEachWrongWordOfTheInnerRevokesTheSession() throws {
		let words: [(String, String, Int32)] = [
			("echo NONSENSE >&3; sleep 5", "the inner sent an unparsable acknowledgement", failed),
			("echo TRANSPORTED 1 >&3; sleep 5", "the inner answered TRANSPORTED 1 out of sequence", failed),
			("echo FAILED 74 >&3; sleep 5", "the inner reported FAILED 74 (\(LeaseWorkerExit(rawValue: 74).map { "\($0)" } ?? "unknown"))", 74),
			("echo FAILED 9 >&3; sleep 5", "the inner reported FAILED 9 (unknown)", 9),
			("echo FENCED >&3; sleep 5", "the inner answered FENCED out of sequence", failed),
			("printf '\\n' >&3; sleep 5", "the inner sent an invalid private read", failed),
			("exit 0", "the inner closed its socket without FENCED (inner silence budget 17.50 s)", failed),
		]
		for (answer, reason, exit) in words {
			renew()
			script["ACTIVATE 1"] = answer
			XCTAssertEqual(run(try outer()), exit, answer)
			XCTAssertEqual(diagnostics, [lost(reason, exit)], answer)
			XCTAssertEqual(heard, ["ACTIVATE 1", "STOP"], "another inner revokes it")
			XCTAssertEqual(guardian.calls, ["arm", "retire", "close"])
			XCTAssertEqual(guardian.open, 0)
		}
	}

	func testALastWordReadWithTheHangUpStillCounts() throws {
		func terminal(_ item: inout pollfd, _ timeout: Int32) -> Int32 { item.revents = Int16(POLLHUP); return 1 }
		let words: [(String, String)] = [
			("echo NONSENSE >&3; exit 0", "the inner closed its socket after an unparsable acknowledgement"),
			("echo FAILED 9 >&3; exit 0", "the inner reported FAILED 9 (unknown)"),
			("echo FENCED >&3; exit 0", "the inner closed its socket without FENCED (inner silence budget 17.50 s)"),
			("printf 'FAILED 9\\nFAILED 9\\n' >&3; exit 0", "the inner closed its socket without FENCED (inner silence budget 17.50 s)"),
			("echo READY 1 >&3; exit 0", "the inner closed its socket without FENCED (inner silence budget 17.50 s)"),
		]
		for (answer, reason) in words {
			renew()
			script["ACTIVATE 1"] = answer
			let exit = reason.contains("FAILED 9") ? 9 : failed
			XCTAssertEqual(run(try outer(boundary: terminal)), exit, answer)
			XCTAssertEqual(diagnostics, [lost(reason, exit)], answer)
		}
		renew()
		script["STOP"] = "echo FENCED >&3; exit 0"
		XCTAssertEqual(run(try outer(boundary: { item, _ in item.revents = 0; return 0 })) { say("STOP") }, success)
	}

	func testABoundaryThatCannotBeReadRevokesTheSession() throws {
		XCTAssertEqual(run(try outer(boundary: { _, _ in errno = EBADF; return -1 })), failed)
		XCTAssertEqual(diagnostics, [lost("the private socket boundary poll failed")])
		XCTAssertEqual(guardian.calls, ["arm", "retire", "close"])
	}

	func testAWaitThatFailsRevokesTheSession() throws {
		XCTAssertEqual(run(try outer(poller: { _, _ in errno = EBADF; return -1 })), failed)
		XCTAssertEqual(diagnostics, [lost("supervision poll failed with errno \(EBADF)")])
		renew()
		var calls = 0
		XCTAssertEqual(run(try outer(poller: { _, timeout in calls += 1; errno = EINVAL; return timeout == 0 ? -1 : 0 })), failed)
		XCTAssertEqual(diagnostics, [lost("boundary poll failed with errno \(EINVAL)")])
		XCTAssertEqual(calls, 2)
	}

	func testAnInterruptedWaitIsRepeated() throws {
		var calls = 0
		let status = run(try outer(poller: { descriptors, timeout in
			calls += 1
			if calls % 3 != 0 { errno = EINTR; return -1 }
			return descriptors.withUnsafeMutableBufferPointer { Darwin.poll($0.baseAddress!, nfds_t($0.count), min(timeout, 50)) }
		})) { XCTAssertEqual(next(), "READY"); say("STOP"); XCTAssertEqual(next(), "STOPPED") }
		XCTAssertEqual(status, success)
		XCTAssertEqual(diagnostics, [])
	}

	func testAnInnerThatNeverAnswersIsReplacedInTime() throws {
		script["ACTIVATE 1"] = ":"
		let began = Date()
		XCTAssertEqual(run(try outer()), failed)
		XCTAssertGreaterThan(Date().timeIntervalSince(began), 2.4)
		XCTAssertEqual(diagnostics, [lost("the private command deadline expired")])
	}

	func testAGuardianThatIsGoneStopsEveryLiveWrite() throws {
		guardian.allowsLive = false
		XCTAssertEqual(run(try outer()), failed)
		XCTAssertEqual(diagnostics, [lost("the remap guardian refused the live transport for ACTIVATE 1", last: "no private command was sent")])
		XCTAssertEqual(heard, ["STOP"], "nothing was made live")

		renew()
		guardian.present = false
		XCTAssertEqual(run(try outer()), failed)
		XCTAssertEqual(diagnostics, [lost("the remap guardian generation was gone before READY was published",
			last: "last private command ACTIVATE 1 sent 0.00 s earlier, answered")])

		renew()
		let gone = run(try outer()) { XCTAssertEqual(next(), "READY"); guardian.present = false; say("PAUSE") }
		XCTAssertEqual(gone, failed)
		XCTAssertEqual(diagnostics, [lost("the remap guardian generation was gone when Hammerspoon's input arrived",
			last: "last private command ACTIVATE 1 sent 0.00 s earlier, answered")])

		renew()
		let refused = run(try outer()) { XCTAssertEqual(next(), "READY"); guardian.allowsLive = false; say("RESUME") }
		XCTAssertEqual(refused, failed)
		XCTAssertEqual(diagnostics, [lost("the remap guardian refused the live transport for RESUMED",
			last: "last private command ACTIVATE 1 sent 0.00 s earlier, answered")])
	}

	func testAReadyIsNotSaidForAnInnerThatJustLeft() throws {
		script["ACTIVATE 1"] = "echo READY 1 >&3; while [ ! -e leave ]; do sleep 0.01; done; exit 0"
		let leave = folder.appendingPathComponent("leave")
		var polls = 0
		let status = run(try outer(boundary: { item, timeout in
			polls += 1
			// The first look follows the read; the second one stands just before the answer is said.
			guard polls > 1 else { item.revents = 0; return 0 }
			return Darwin.poll(&item, 1, 10_000)
		}, before: { try? Data().write(to: leave) }))
		XCTAssertEqual(status, failed)
		XCTAssertEqual(diagnostics, [lost("the inner socket closed before READY was published",
			last: "last private command ACTIVATE 1 sent 0.00 s earlier, answered")])
	}

	func testAnEngineThatNoLongerListensEndsTheSession() throws {
		Darwin.close(answers[0]); answers[0] = -1
		XCTAssertEqual(run(try outer()), success)
		XCTAssertEqual(diagnostics, ["Hammerspoon closed its input without STOP; last private command ACTIVATE 1 sent 0.00 s earlier, answered."])
		XCTAssertEqual(heard, ["ACTIVATE 1", "STOP"])
	}

	func testARevocationIsTriedThreeTimesThenLeftToTheGuardian() throws {
		for answer in ["exit 0", "printf '\\n' >&3; exit 0", "echo FAILED 9 >&3; exit 0"] {
			renew()
			script["ACTIVATE 1"] = "exit 0"
			script["STOP"] = answer
			XCTAssertEqual(run(try outer()), failed)
			XCTAssertEqual(heard, ["ACTIVATE 1", "STOP", "STOP", "STOP"])
			XCTAssertEqual(diagnostics.last, "the replacement fence exhausted its budget; the guardian keeps the durable record.")
			XCTAssertEqual(guardian.calls, ["arm", "close"], "its record stays for the guardian")
			XCTAssertEqual(fences.calls, [])
		}
	}

	func testTheRevocationAloneNeedsNoGuardian() throws {
		XCTAssertEqual(run(try outer(detached: true)), success)
		XCTAssertEqual(heard, ["STOP"])
		XCTAssertEqual(diagnostics, [])
		renew()
		script["STOP"] = "exit 0"
		XCTAssertEqual(run(try outer(detached: true)), failed)
		XCTAssertEqual(diagnostics, ["the detached fence exhausted its budget; the guardian keeps the durable record."])
		renew()
		XCTAssertEqual(run(try outer(detached: true, spawner: NoInner())), success)
		XCTAssertEqual(fences.calls.map(\.endpoint), ["/a tool", "/a tool"], "without an inner it revokes by itself")
	}

	func testAnythingSlowIsNamed() throws {
		script["SET 2"] = "until [ -e late ]; do sleep 0.01; done; echo TRANSPORTED 2 >&3"
		func advance(_ seconds: TimeInterval) { lock.lock(); clock += seconds; lock.unlock() }
		let outer = try outer()
		let status = run(outer) {
			XCTAssertEqual(next(), "READY")
			say("PAUSE")
			LeaseGuardianFixture.until("asked") { heard.contains("SET 2") }
			// The command is heard just before the supervisor notes when it was sent.
			for _ in 0..<50 { usleep(LauncherTimings.testFastPoll.microseconds) }
			advance(1.25)
			XCTAssertTrue(FileManager.default.createFile(atPath: folder.appendingPathComponent("late").path, contents: nil))
			XCTAssertEqual(next(), "PAUSED")
			say("STOP")
		}
		XCTAssertEqual(status, success)
		XCTAssertEqual(diagnostics, ["SET 2 answered TRANSPORTED 2 after 1.25 s (deadline 2.50 s)."])
	}
}
