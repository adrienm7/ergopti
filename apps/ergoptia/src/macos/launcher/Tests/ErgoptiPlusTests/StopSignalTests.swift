// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/StopSignalTests.swift

// ==============================================================================
// MODULE: Stop Signal Tests
// DESCRIPTION:
// A role may be asked to stop at the very instant it begins to follow the signals
// itself. Another thread installs its listener, so there is a moment when the
// signal has no effect of its own any more and nobody listens yet. A stop sent
// then must end the role like any other, at once and in its normal order.
// ==============================================================================

import CPOSIXCompatibility
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class StopSignalTests: XCTestCase {
	/// Asks the role to stop once the signal has lost its default effect there. Where the system does not show that,
	/// the stop is sent after a delay that differs each round.
	private func stopAsItBeginsToFollow(_ process: pid_t, round: Int) {
		let path = "/proc/\(process)/status"
		guard FileManager.default.fileExists(atPath: path) else {
			usleep(LauncherTimings.testFastPoll.microseconds * useconds_t(round))
			XCTAssertEqual(kill(process, SIGTERM), 0)
			return
		}
		let deadline = Date(timeIntervalSinceNow: 20)
		var bytes = [UInt8](repeating: 0, count: 4_096)
		while Date() < deadline {
			let file = Darwin.open(path, O_RDONLY | O_CLOEXEC)
			guard file >= 0 else { return XCTFail("it is gone") }
			let count = Darwin.read(file, &bytes, bytes.count)
			Darwin.close(file)
			let status = String(decoding: bytes.prefix(max(0, count)), as: UTF8.self)
			let follows = ["SigIgn:\t", "SigCgt:\t"].contains { name in
				guard let at = status.range(of: name) else { return false }
				return (UInt64(status[at.upperBound...].prefix(16), radix: 16) ?? 0) & (1 << UInt64(SIGTERM - 1)) != 0
			}
			if follows { XCTAssertEqual(kill(process, SIGTERM), 0); return }
		}
		XCTFail("it never followed the signal")
	}
	/// Starts and stops the role twenty times; each must end by that stop, long before its own limit.
	private func assertNoStopIsLost(limit milliseconds: Int, status: Int32, line: UInt = #line, _ start: () throws -> LauncherRoleProcess) throws {
		for round in 1...20 {
			let role = try start()
			defer { role.end() }
			stopAsItBeginsToFollow(role.process, round: round)
			let asked = ProcessInfo.processInfo.systemUptime, end = role.exit()
			guard ProcessInfo.processInfo.systemUptime - asked < Double(milliseconds) / 2_000 else {
				return XCTFail("the stop of round \(round) was lost: it ended with \(end.map(String.init) ?? "nothing")", line: line)
			}
			// Before it follows the signal, the signal itself ends it.
			XCTAssertTrue([status, -SIGTERM].contains(end), "round \(round) ended with \(end.map(String.init) ?? "nothing")", line: line)
		}
	}

	func testTheWorkerOfTheModelServerNeverLosesAStop() throws {
		let limit = 10_000
		try assertNoStopIsLost(limit: limit, status: 64) {
			try LauncherRoleProcess([ManagedOllamaAPIWorker.probeFlag, String(limit)], changes: ["HOME": "/private/home"])
		}
	}

	/// The stop reaches the guardian of the installer, which the bridge starts after it began to follow the signals.
	func testAnInstallerBridgeNeverLosesAStop() throws {
		let limit = 10_000
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("stop " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: folder)) }
		let receipt = folder.appendingPathComponent("receipt").path, program = folder.appendingPathComponent("guardian").path
		try "#!/bin/sh\nread -r request <&3; read -r clock <&3; read -r order <&3; echo 'RETIRED 143 143 1 5 9' >&3\n"
			.write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		let request: [String: Any] = ["version": 1, "source_path": "/engine/ensure-mlx-deps.sh", "source_sha256": String(repeating: "0", count: 64),
			"environment": [["PROJECT_ROOT", "/a"]], "timeout_ms": limit, "receipt_path": receipt, "nonce": "a-nonce"]
		let line = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self) + "\n"
		try assertNoStopIsLost(limit: limit, status: 130) {
			unlink(receipt)
			XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
			let bridge = try LauncherRoleProcess(["--managed-pty-worker", String(limit)], named: program)
			bridge.say(line)
			return bridge
		}
	}

	/// The listener comes late here, as on a busy machine: nobody is told that it is there before it is, and what came
	/// meanwhile is kept. The signal is one that no other test follows and that ends nothing.
	func testASignalThatComesBeforeTheListenerIsKeptUntilItIsThere() {
		let queue = DispatchQueue(label: "test.stop"), heard = ManagedLocked(0), returned = DispatchSemaphore(value: 0)
		let sources = ManagedLocked<[DispatchSourceSignal]>([])
		queue.suspend()
		Thread.detachNewThread {
			let listeners = listenForStopSignals([SIGWINCH], on: queue) { heard.change { $0 += 1 } }
			sources.change { $0 = listeners }
			returned.signal()
		}
		let deadline = Date(timeIntervalSinceNow: 20)
		while ergopti_signal_disposition_is_default(SIGWINCH) == 1 && Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertEqual(kill(getpid(), SIGWINCH), 0)
		XCTAssertEqual(returned.wait(timeout: .now() + 0.2), .timedOut, "it said the listener was there")
		queue.resume()
		XCTAssertEqual(returned.wait(timeout: .now() + 20), .success)
		XCTAssertGreaterThan(heard.value, 0)
		for source in sources.value { source.cancel() }
	}
}

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
extension InstalledPhysicalSourceBoundaryTests {
	/// It already holds the installed image and its peer then: it must neither end on the spot nor go on.
	func testAStopAskedAsTheBridgeBeginsToListenIsNeverLost() throws {
		let former = Darwin.signal(SIGTERM, SIG_DFL)
		defer { _ = Darwin.signal(SIGTERM, former) }
		let over = ManagedLocked(false), patience = 10.0, ready = DispatchSemaphore(value: 0)
		let late = ManagedLocked(false)
		Thread.detachNewThread {
			ready.signal()
			while ergopti_signal_disposition_is_default(SIGTERM) == 1 && !over.value {}
			kill(getpid(), SIGTERM)
			let deadline = Date(timeIntervalSinceNow: patience)
			while !over.value && Date() < deadline { usleep(LauncherTimings.testPoll.microseconds) }
			guard !over.value else { return }
			// It was lost: the input ends instead, so that the test does too.
			late.change { $0 = true }
		}
		ready.wait()
		let script = """
		trap ': > asked' TERM
		: > follows
		\(say(prepared))
		while [ ! -e asked ]; do sleep 0.02; done
		\(say(retired))
		exit 0
		"""
		let (said, exit) = try run(script, react: { _ in
			while !over.value && !late.value && self.text("asked") == nil { usleep(LauncherTimings.testPoll.microseconds) }
			return late.value ? "" : nil
		})
		over.change { $0 = true }
		XCTAssertFalse(late.value, "the stop was lost")
		if text("follows") == nil {
			// The program was asked before it could answer: the signal ended it, and it had nothing to retire.
			XCTAssertEqual(exit, 70)
			XCTAssertEqual(said, [])
		} else {
			XCTAssertEqual(exit, 0)
			XCTAssertEqual(said, [prepared, retired])
		}
	}
}
#endif
