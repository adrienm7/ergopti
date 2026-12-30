// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseSessionBoundaryTests.swift

// ==============================================================================
// MODULE: Lease Session Boundary Tests
// DESCRIPTION:
// The supervisor of a keyboard session at its edges: words that arrive as a wait
// ends, an answer with more behind it, a session stopped while its process
// leaves, a replacement that never proves its revocation, and how long it sleeps
// when nothing is asked. The other process is a script; the pipes are real.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

private final class EdgeGuardian: LeaseGuardianRegistering {
	var present = true, live = 0, leavesAtLive = Int.max
	var onArm: () -> Void = {}
	var childCloseDescriptors: [Int32] = []
	func arm() -> Bool { onArm(); return true }
	func guardianStillPresent() -> Bool { present }
	func beginLiveTransport() -> Bool {
		live += 1
		if live >= leavesAtLive { present = false }
		return true
	}
	func endLiveTransport() {}
	func cancelBeforeActivation() {}
	func retireAfterFence() {}
	func closePreservingAbandonment() {}
}

final class LeaseSessionBoundaryTests: XCTestCase {
	private let token = "0123456789abcdef0123456789abcdef"
	private let failed = LeaseWorkerExit.innerFailed.rawValue
	private var folder: URL!, files = 0
	private var guardian = EdgeGuardian()
	private var orders: [Int32] = [-1, -1], answers: [Int32] = [-1, -1]
	private let lock = NSLock()
	private var said: [String] = []
	private var clock: TimeInterval = 100
	private var script: [String: String] = [:]

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("a boundary " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		files = steadyOpenFileCount()
		XCTAssertEqual(pipe(&orders), 0)
		XCTAssertEqual(pipe(&answers), 0)
		for descriptor in orders + answers { XCTAssertEqual(fcntl(descriptor, F_SETFD, FD_CLOEXEC), 0) }
		script = ["ACTIVATE 1": "echo READY 1 >&3", "SET 2": "echo TRANSPORTED 2 >&3", "STOP": "echo FENCED >&3; exit 0"]
	}
	override func tearDownWithError() throws {
		(orders + answers).filter { $0 >= 0 }.forEach { Darwin.close($0) }
		assertOpenFiles(comeBackTo: files, "every file is closed")
		var status: Int32 = 0
		XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, "every process is collected")
		try FileManager.default.removeItem(at: folder)
	}

	private var diagnostics: [String] { lock.lock(); defer { lock.unlock() }; return said }
	private func now() -> TimeInterval { lock.lock(); defer { lock.unlock() }; return clock }
	private func advance(_ seconds: TimeInterval) { lock.lock(); clock += seconds; lock.unlock() }
	private func file(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private var heard: [String] {
		((try? String(contentsOfFile: file("heard"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
	}

	private static func real(_ descriptors: inout [pollfd], _ timeout: Int32) -> Int32 {
		descriptors.withUnsafeMutableBufferPointer { Darwin.poll($0.baseAddress!, nfds_t($0.count), timeout) }
	}
	private func outer(detached: Bool = false, input: Int32? = nil, poller: @escaping LeasePolling = LeaseSessionBoundaryTests.real,
		boundary: @escaping LeaseDescriptorPolling = pollLeaseDescriptor, uptime: (() -> TimeInterval)? = nil,
		spawned: @escaping () -> Void = {}) throws -> KarabinerLeaseOuterRuntime {
		struct Told: LeaseInnerSpawning {
			let path: String, after: () -> Void
			func spawn(identity: LeaseIdentity) -> SpawnedLeaseInner? {
				let inner = PosixLeaseInnerSpawner(executablePath: path).spawn(identity: identity)
				after()
				return inner
			}
		}
		let cases = script.map { "'\($0)') \($1);;" }.joined(separator: "\n")
		let text = "#!/bin/sh\ncd \"$(dirname \"$0\")\"\nwhile read -r line <&3; do echo \"$line\" >> heard; case \"$line\" in\n\(cases)\nesac; done\n"
		try text.write(toFile: file("launcher"), atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(file("launcher"), 0o755), 0)
		let identity = LeaseIdentity(cliPath: "/a tool", token: token, modeName: "ergopti_mode_" + token,
			revokedName: "ergopti_revoked_" + token, initialMode: kLeaseModeActive, heartbeatSeconds: 5)
		return KarabinerLeaseOuterRuntime(identity: identity, detached: detached, spawner: Told(path: file("launcher"), after: spawned),
			guardianRegistration: detached ? nil : guardian, parentInputDescriptor: input ?? orders[0], parentOutputDescriptor: answers[1],
			uptime: uptime ?? { ProcessInfo.processInfo.systemUptime }, poller: poller, boundaryPoller: boundary,
			diagnostic: { text in self.lock.lock(); self.said.append(text); self.lock.unlock() }, diagnosticClock: { self.now() })
	}
	private func run(_ outer: KarabinerLeaseOuterRuntime, line: UInt = #line, _ talk: () -> Void = {}) -> Int32? {
		var status: Int32?
		let ended = DispatchSemaphore(value: 0)
		DispatchQueue.global(qos: .userInitiated).async { status = outer.run(); ended.signal() }
		talk()
		guard ended.wait(timeout: .now() + 30) == .success else { XCTFail("the session never ended", line: line); return nil }
		return status
	}
	private func say(_ text: String) { XCTAssertTrue(writeLeaseLine(text, to: orders[1])) }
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
	/// The timed wait always ends with nothing: everything is found by the second look.
	private static let late: LeasePolling = { descriptors, timeout in
		guard timeout == 0 else { usleep(LauncherTimings.testPoll.microseconds); return 0 }
		return LeaseSessionBoundaryTests.real(&descriptors, 0)
	}

	func testOrdersThatArriveAsAWaitEndsAreObeyed() throws {
		let status = run(try outer(poller: Self.late)) {
			XCTAssertEqual(next(), "READY")
			say("PAUSE")
			XCTAssertEqual(next(), "PAUSED")
			say("STOP")
			XCTAssertEqual(next(), "STOPPED")
		}
		XCTAssertEqual(status, LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(diagnostics, [])
	}

	func testAHangUpFoundAsAWaitEndsEndsTheSession() throws {
		XCTAssertEqual(run(try outer(poller: Self.late)) { XCTAssertEqual(next(), "READY"); hangUp() }, LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(heard, ["ACTIVATE 1", "STOP"])
	}

	func testALossFoundAsAWaitEndsKeepsItsOwnStatus() throws {
		let status = run(try outer(poller: Self.late)) { XCTAssertEqual(next(), "READY"); guardian.present = false; say("PAUSE") }
		XCTAssertEqual(status, failed)
	}

	func testAProcessThatLeavesAsAWaitEndsIsALoss() throws {
		script["SET 2"] = "exit 0"
		let status = run(try outer(poller: Self.late)) { XCTAssertEqual(next(), "READY"); say("PAUSE") }
		XCTAssertEqual(status, failed)
		XCTAssertTrue(diagnostics.first?.contains("without FENCED") == true, "\(diagnostics)")
	}

	/// Bytes still waiting behind an answer are no hang-up: the answer is said as usual.
	func testAnAnswerWithMoreBehindItIsStillSaid() throws {
		let status = run(try outer(boundary: { item, _ in item.revents = Int16(POLLIN); return 1 })) {
			XCTAssertEqual(next(), "READY")
			say("PAUSE")
			XCTAssertEqual(next(), "PAUSED")
			say("STOP")
			XCTAssertEqual(next(), "STOPPED")
		}
		XCTAssertEqual(status, LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(diagnostics, [])
	}

	/// Even a failed heartbeat is an answer about the live session: it needs the guardian that was there.
	func testAFailedHeartbeatIsNotSaidOnceTheGuardianIsGone() throws {
		script["HEARTBEAT 1 7"] = "echo HEARTBEAT_FAILED 7 >&3"
		guardian.leavesAtLive = 2
		var answer: String?
		let status = run(try outer()) {
			XCTAssertEqual(next(), "READY")
			say("PING 7")
			hangUpAfterSilence(&answer)
		}
		XCTAssertNil(answer)
		XCTAssertEqual(status, failed)
		XCTAssertTrue(diagnostics.first?.contains("gone before PING_FAILED 7 was published") == true, "\(diagnostics)")
	}
	/// Keeps the next line, waiting a moment only, then hangs up so that a wrong session still ends.
	private func hangUpAfterSilence(_ answer: inout String?) {
		var item = pollfd(fd: answers[0], events: Int16(POLLIN), revents: 0)
		if Darwin.poll(&item, 1, 3_000) > 0 { answer = next() }
		hangUp()
	}

	func testAStoppedSessionWhoseProcessLeftSilentlyIsNoLoss() throws {
		script["STOP"] = "if [ -e once ]; then echo FENCED >&3; fi; : > once; exit 0"
		let status = run(try outer()) { XCTAssertEqual(next(), "READY"); say("STOP"); XCTAssertEqual(next(), "STOPPED") }
		XCTAssertEqual(status, LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(diagnostics, [])
		XCTAssertEqual(heard, ["ACTIVATE 1", "STOP", "STOP"])
	}

	func testAHangUpAfterAStopIsNotReported() throws {
		script["STOP"] = "while [ ! -e go ]; do sleep 0.01; done; echo FENCED >&3; exit 0"
		let status = run(try outer()) {
			XCTAssertEqual(next(), "READY")
			say("STOP")
			LeaseGuardianFixture.until("asked") { heard.contains("STOP") }
			hangUp()
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			XCTAssertTrue(FileManager.default.createFile(atPath: file("go"), contents: nil))
		}
		XCTAssertEqual(status, LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(diagnostics, [])
	}

	/// An input that ends without hanging up, as a socket half closed or an empty file, still stops the session.
	func testAnInputThatOnlyEndsStopsTheSession() throws {
		let nothing = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(nothing) }
		XCTAssertEqual(run(try outer(input: nothing)), LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(heard.last, "STOP")
	}

	func testExactlyOneSecondOfDelayIsNamed() throws {
		script["SET 2"] = "while [ ! -e go ]; do sleep 0.01; done; echo TRANSPORTED 2 >&3"
		guardian.onArm = { self.advance(0.5) }
		let status = run(try outer(spawned: { self.advance(0.5) })) {
			XCTAssertEqual(next(), "READY")
			say("PAUSE")
			LeaseGuardianFixture.until("asked") { heard.contains("SET 2") }
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			advance(1)
			XCTAssertTrue(FileManager.default.createFile(atPath: file("go"), contents: nil))
			XCTAssertEqual(next(), "PAUSED")
			say("STOP")
		}
		XCTAssertEqual(status, LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(diagnostics, ["activation preparation took 1.00 s (guardian ARM 0.50 s, inner spawn 0.50 s).",
			"SET 2 answered TRANSPORTED 2 after 1.00 s (deadline 2.50 s)."])
	}

	/// With nothing asked the supervisor sleeps until something happens; with an order it waits its time only.
	/// An answer that is already there leaves nothing to wait for, so each one is held until its wait began.
	func testTheSupervisorSleepsAsLongAsItsOrderAllows() throws {
		script["ACTIVATE 1"] = "while [ ! -e ready ]; do sleep 0.01; done; echo READY 1 >&3"
		script["STOP"] = "while [ ! -e fenced ]; do sleep 0.01; done; echo FENCED >&3; exit 0"
		var asked: [Int32] = []
		var waits: [Int32] { lock.lock(); defer { lock.unlock() }; return asked }
		func answer(_ name: String, onceWaiting timeout: Int32) {
			LeaseGuardianFixture.until("waits \(timeout)") { waits.contains(timeout) }
			XCTAssertTrue(FileManager.default.createFile(atPath: file(name), contents: nil))
		}
		let status = run(try outer(poller: { descriptors, timeout in
			if timeout != 0 { self.lock.lock(); asked.append(timeout); self.lock.unlock() }
			return LeaseSessionBoundaryTests.real(&descriptors, timeout < 0 ? -1 : min(timeout, 2_000))
		}, uptime: { 100 })) {
			answer("ready", onceWaiting: 2_500)
			XCTAssertEqual(next(), "READY")
			LeaseGuardianFixture.until("waits for ever") { waits.contains(-1) }
			say("STOP")
			answer("fenced", onceWaiting: 3_750)
			XCTAssertEqual(next(), "STOPPED")
		}
		XCTAssertEqual(status, LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(waits.first, 2_500)
		XCTAssertEqual(waits.filter { $0 != -1 && $0 != 2_500 && $0 != 3_750 }, [])
	}

	// ===== The replacement that revokes =====

	private let exhausted = "the detached fence exhausted its budget; the guardian keeps the durable record."

	func testAProofWithoutItsLineEndStillCounts() throws {
		script["STOP"] = "printf FENCED >&3; exit 0"
		XCTAssertEqual(run(try outer(detached: true)), LeaseWorkerExit.success.rawValue)
		XCTAssertEqual(heard, ["STOP"])
	}

	func testAnotherLastWordIsNoProof() throws {
		script["STOP"] = "printf READY >&3; exit 0"
		XCTAssertEqual(run(try outer(detached: true)), failed)
		XCTAssertEqual(diagnostics, [exhausted])
	}

	func testASilentReplacementIsNeverTakenForARevocation() throws {
		script["STOP"] = ":"
		let began = Date()
		XCTAssertEqual(run(try outer(detached: true)), failed)
		XCTAssertEqual(heard, ["STOP", "STOP", "STOP"])
		XCTAssertEqual(diagnostics, [exhausted])
		XCTAssertLessThan(Date().timeIntervalSince(began), 25)
	}

	func testATimeAlreadyOverIsNeverARevocation() throws {
		script["STOP"] = "exit 0"
		var time: TimeInterval = 100
		XCTAssertEqual(run(try outer(detached: true, uptime: { time += 10; return time })), failed)
		XCTAssertEqual(diagnostics, [exhausted])
	}
}
