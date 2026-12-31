// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseSessionStage.swift

// ==============================================================================
// MODULE: Lease Session Stage
// DESCRIPTION:
// What the edge tests of a keyboard session share: a script in the place of the
// process that holds the session, a supervisor with real pipes around it, and a
// thread whose system calls a test can interrupt.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// Answers as a guardian that is there; counts what it is asked.
final class StageGuardian: LeaseGuardianRegistering {
	private(set) var open = 0, retired = 0
	let childCloseDescriptors: [Int32] = []
	func arm() -> Bool { true }
	func guardianStillPresent() -> Bool { true }
	func beginLiveTransport() -> Bool { open += 1; return true }
	func endLiveTransport() { open -= 1 }
	func cancelBeforeActivation() {}
	func retireAfterFence() { retired += 1 }
	func closePreservingAbandonment() {}
}

/// Starts a real inner, then tells the test before the session goes on.
private struct ToldSpawner: LeaseInnerSpawning {
	let path: String, after: (SpawnedLeaseInner) -> Void
	func spawn(identity: LeaseIdentity) -> SpawnedLeaseInner? {
		let inner = PosixLeaseInnerSpawner(executablePath: path).spawn(identity: identity)
		if let inner { after(inner) }
		return inner
	}
}

final class LeaseSessionStage {
	static let token = "0123456789abcdef0123456789abcdef"
	static let identity = LeaseIdentity(cliPath: "/a tool", token: token, modeName: "ergopti_mode_" + token,
		revokedName: "ergopti_revoked_" + token, initialMode: kLeaseModeActive, heartbeatSeconds: 5)
	let folder: URL, guardian = StageGuardian()
	private(set) var orders: [Int32] = [-1, -1], answers: [Int32] = [-1, -1]
	private let said = ManagedLocked<[String]>([]), files: Int
	/// What the script does for each order; an order that is not here is left without an answer.
	var script = ["ACTIVATE 1": "echo READY 1 >&3", "SET 2": "echo TRANSPORTED 2 >&3", "STOP": "echo FENCED >&3; exit 0"]
	var diagnostics: [String] { said.value }

	init() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("a stage " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		files = steadyOpenFileCount()
		XCTAssertEqual(pipe(&orders), 0)
		XCTAssertEqual(pipe(&answers), 0)
		for descriptor in orders + answers { XCTAssertEqual(fcntl(descriptor, F_SETFD, FD_CLOEXEC), 0) }
	}
	/// Checks that the session left neither a file nor a process behind.
	func strike(line: UInt = #line) throws {
		(orders + answers).filter { $0 >= 0 }.forEach { Darwin.close($0) }
		assertOpenFiles(comeBackTo: files, "every file is closed", line: line)
		var status: Int32 = 0
		XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, "every process is collected", line: line)
		try FileManager.default.removeItem(at: folder)
	}

	// ===== Its files =====

	func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: path(name)) }
	func make(_ name: String) { XCTAssertTrue(FileManager.default.createFile(atPath: path(name), contents: nil)) }
	/// Every order the scripts received, in turn.
	var heard: [String] {
		((try? String(contentsOfFile: path("heard"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
	}
	/// Writes a program that runs in the folder of the stage.
	func program(_ text: String, named name: String = "program") throws -> String {
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + text + "\n").write(toFile: path(name), atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(path(name), 0o755), 0)
		return path(name)
	}
	func inner(_ text: String) throws -> SpawnedLeaseInner {
		try XCTUnwrap(PosixLeaseInnerSpawner(executablePath: try program(text)).spawn(identity: Self.identity))
	}

	// ===== Its supervisor =====

	static func real(_ descriptors: inout [pollfd], _ timeout: Int32) -> Int32 {
		descriptors.withUnsafeMutableBufferPointer { Darwin.poll($0.baseAddress!, nfds_t($0.count), timeout) }
	}
	/// The timed wait always ends with nothing: everything is found by the second look.
	static let late: LeasePolling = { descriptors, timeout in
		guard timeout == 0 else { usleep(LauncherTimings.testPoll.microseconds); return 0 }
		return LeaseSessionStage.real(&descriptors, 0)
	}
	/// - Parameter launcher: The whole program of the inner, in place of the one that reads and answers `script`.
	func supervisor(detached: Bool = false, launcher: String? = nil, poller: @escaping LeasePolling = LeaseSessionStage.real,
		boundary: @escaping LeaseDescriptorPolling = pollLeaseDescriptor, before: @escaping () -> Void = {},
		uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
		spawned: @escaping (SpawnedLeaseInner) -> Void = { _ in }) throws -> KarabinerLeaseOuterRuntime {
		let cases = script.map { "'\($0)') \($1);;" }.joined(separator: "\n")
		let reader = "while read -r line <&3; do echo \"$line\" >> heard; case \"$line\" in\n\(cases)\nesac; done"
		let said = self.said
		return KarabinerLeaseOuterRuntime(identity: Self.identity, detached: detached,
			spawner: ToldSpawner(path: try program(launcher ?? reader, named: "launcher"), after: spawned),
			guardianRegistration: detached ? nil : guardian, parentInputDescriptor: orders[0], parentOutputDescriptor: answers[1],
			uptime: uptime, poller: poller, boundaryPoller: boundary, beforeLiveAcknowledgementPublish: before,
			diagnostic: { text in said.change { $0.append(text) } }, diagnosticClock: { 100 })
	}
	/// Runs a session on another thread; `talk` plays the engine.
	func run(_ outer: KarabinerLeaseOuterRuntime, line: UInt = #line, _ talk: () -> Void = {}) -> Int32? {
		let session = InterruptedThread { outer.run() }
		talk()
		return session.result(line: line)
	}
	func say(_ text: String) { XCTAssertTrue(writeLeaseLine(text, to: orders[1])) }
	func hangUp() { Darwin.close(orders[1]); orders[1] = -1 }
	func stopListening() { Darwin.close(answers[0]); answers[0] = -1 }
	/// The next line the engine receives, or nil after a bounded time.
	func next() -> String? {
		var line: [UInt8] = [], byte: UInt8 = 0
		while true {
			var item = pollfd(fd: answers[0], events: Int16(POLLIN), revents: 0)
			guard Darwin.poll(&item, 1, 20_000) > 0, Darwin.read(answers[0], &byte, 1) == 1 else { return nil }
			if byte == 10 { return String(decoding: line, as: UTF8.self) }
			line.append(byte)
		}
	}
	/// Waits until the other end of this descriptor has left.
	static func waitForHangUp(_ descriptor: Int32, line: UInt = #line) {
		LeaseGuardianFixture.until("the other side left", line: line) {
			// A Mac says nothing at all about a descriptor nothing was asked of, not even that its other end left.
			var item = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
			return Darwin.poll(&item, 1, 0) == 1 && item.revents & Int16(POLLHUP) != 0
		}
	}
}

/// Runs a body on a thread of its own, so that a signal reaches the very call it waits in.
final class InterruptedThread<Result> {
	private let thread = ManagedLocked<pthread_t?>(nil), outcome = ManagedLocked<Result?>(nil), done = DispatchSemaphore(value: 0)
	var ended: Bool { outcome.value != nil }

	init(_ body: @escaping () -> Result) {
		let thread = self.thread, outcome = self.outcome, done = self.done
		Thread.detachNewThread {
			thread.change { $0 = pthread_self() }
			let result = body()
			// The number of the thread is only used while it surely lives.
			thread.change { $0 = nil }
			outcome.change { $0 = result }
			done.signal()
		}
	}
	/// Interrupts whatever the thread waits in, several times, each time once it had time to wait again.
	func interrupt(_ times: Int) {
		for _ in 0..<times {
			usleep(LauncherTimings.testLeaseLineInterval.microseconds)
			thread.change { if let thread = $0 { pthread_kill(thread, SIGUSR2) } }
		}
		usleep(LauncherTimings.testLeaseLineInterval.microseconds)
	}
	func result(line: UInt = #line) -> Result? {
		guard done.wait(timeout: .now() + 30) == .success else { XCTFail("it never ended", line: line); return nil }
		return outcome.value
	}
}

extension XCTestCase {
	/// Makes SIGUSR2 interrupt a system call and do nothing else, until the test ends.
	func letSignalsInterrupt() {
		var previous = sigaction(), action = sigaction()
		XCTAssertEqual(sigaction(SIGUSR2, nil, &previous), 0)
		signal(SIGUSR2, { _ in })
		XCTAssertEqual(sigaction(SIGUSR2, nil, &action), 0)
		action.sa_flags = 0
		XCTAssertEqual(sigaction(SIGUSR2, &action, nil), 0)
		addTeardownBlock { sigaction(SIGUSR2, &previous, nil) }
	}
}
