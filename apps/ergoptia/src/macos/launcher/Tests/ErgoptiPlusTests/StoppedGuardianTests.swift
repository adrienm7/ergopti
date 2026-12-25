// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/StoppedGuardianTests.swift

// ==============================================================================
// MODULE: Stopped Guardian Tests
// DESCRIPTION:
// Each bridge starts its guardian stopped, then looks again at the program it
// started. One that was replaced meanwhile, or that cannot be woken, is ended
// without having run, and a child whose end is unknown is never said to be gone.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class StoppedGuardianTests: XCTestCase {
	private var folder: URL!
	private var system = StoppedGuardianSystem()
	private var signalled: [Int32] = [], child: pid_t = 0

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("stopped " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try "#!/bin/sh\necho ran > \"$(dirname \"$0\")/ran\"\n".write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }
	private var program: String { folder.appendingPathComponent("guardian").path }

	/// The system, with every signal written down.
	private func begin() {
		system = StoppedGuardianSystem(); signalled = []; child = 0
		let signal = system.signal
		system.signal = { self.child = $0; self.signalled.append($1); return signal($0, $1) }
	}
	/// Runs the bridge with nothing to read, and gives what it writes.
	private func said(_ bridge: () -> Int32) -> (text: String, status: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		fflush(stdout)
		let output = dup(STDOUT_FILENO), input = dup(STDIN_FILENO), null = open("/dev/null", O_RDONLY)
		XCTAssertEqual(dup2(ends[1], STDOUT_FILENO), STDOUT_FILENO)
		XCTAssertEqual(dup2(null, STDIN_FILENO), STDIN_FILENO)
		let status = bridge()
		XCTAssertEqual(dup2(output, STDOUT_FILENO), STDOUT_FILENO)
		XCTAssertEqual(dup2(input, STDIN_FILENO), STDIN_FILENO)
		for descriptor in [ends[1], output, input, null] { Darwin.close(descriptor) }
		let text = String(decoding: FileHandle(fileDescriptor: ends[0], closeOnDealloc: true).readDataToEndOfFile(), as: UTF8.self)
		return (text, status)
	}
	private func assertNeverRan(_ name: String, line: UInt = #line) {
		XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("ran").path), name, line: line)
		XCTAssertEqual(kill(child, 0), -1, "\(name): it is gone", line: line)
	}
	/// Each way a guardian is given up before it runs, and the reason that is then said.
	private func refusals() -> [(String, Int32, [Int32], () -> Void)] {
		[("replaced", ESTALE, [SIGKILL], {
			var looks = 0
			let identity = self.system.identity
			self.system.identity = { looks += 1; return looks == 1 ? identity($0) : LeaseExecutableIdentity.parse(device: "1", inode: "1") }
		}), ("removed", ESTALE, [SIGKILL], {
			var looks = 0
			let identity = self.system.identity
			self.system.identity = { looks += 1; return looks == 1 ? identity($0) : nil }
		}), ("not woken", EPERM, [SIGCONT, SIGKILL], {
			let signal = self.system.signal
			self.system.signal = { child, number in
				guard number == SIGCONT else { return signal(child, number) }
				self.signalled.append(number); errno = EPERM; return -1
			}
		})]
	}
	private func program(_ system: StoppedGuardianSystem) -> (text: String, status: Int32) {
		said { OwnedProgramWorker.runBridge(executable: self.program, maximumRequestBytes: 4096, system) }
	}
	private func query(_ system: StoppedGuardianSystem) -> (text: String, status: Int32) {
		var whole = OwnedAutomationQueryWorker.BridgeSystem(guardian: system)
		whole.image = { _ in ({ true }, { _ in true }) }
		return said { OwnedAutomationQueryWorker.runBridge(arguments: [self.program, "--automation-query-worker", "discover", "19"], whole) }
	}

	func testAProgramsGuardianThatIsNotTheOneStartedNeverRuns() throws {
		let files = openFileCount()
		for index in refusals().indices {
			begin()
			let (name, reason, signals, change) = refusals()[index]
			change()
			let (text, status) = program(system)
			XCTAssertEqual(text, "V1 REFUSED \(reason)\n", name)
			XCTAssertEqual(status, 0, name)
			XCTAssertEqual(Array(signalled.prefix(signals.count)), signals, name)
			assertNeverRan(name)
			XCTAssertEqual(openFileCount(), files, name)
		}
	}

	func testAnInstallersGuardianThatIsNotTheOneStartedNeverRuns() throws {
		let receiptPath = folder.appendingPathComponent("receipt").path
		let fields: [String: Any] = ["version": 1, "source_path": "/engine/ensure-mlx-deps.sh", "source_sha256": String(repeating: "0", count: 64),
			"environment": [["PROJECT_ROOT", "/a"]], "timeout_ms": 20_000, "receipt_path": receiptPath, "nonce": "a-nonce"]
		let bytes = try JSONSerialization.data(withJSONObject: fields), request = try XCTUnwrap(ManagedPTYRequest.parse(bytes))
		XCTAssertTrue(FileManager.default.createFile(atPath: receiptPath, contents: Data(), attributes: [.posixPermissions: 0o600]))
		let receipt = try XCTUnwrap(ManagedPTYReceipt(receiptPath))
		defer { Darwin.close(receipt.descriptor) }
		let files = openFileCount()
		for index in refusals().indices {
			begin()
			let (name, _, _, change) = refusals()[index]
			let started = ProcessInfo.processInfo.systemUptime
			change()
			let (text, status) = said {
				ManagedPTYWorker.bridge(executable: self.program, input: bytes, request: request, receipt: receipt, started: started,
					parent: getppid(), latch: ManagedPTYSignalLatch(), self.system)
			}
			XCTAssertEqual(text, "", name)
			XCTAssertEqual(status, 74, name)
			XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("ran").path), name)
			XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "\(name): no child is left")
			XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: receiptPath)), Data(), name)
			XCTAssertEqual(openFileCount(), files, name)
		}
	}

	func testAQuerysGuardianThatIsNotTheOneStartedNeverRuns() throws {
		let files = openFileCount()
		for index in refusals().indices {
			begin()
			let (name, reason, signals, change) = refusals()[index]
			change()
			let (text, status) = query(system)
			XCTAssertEqual(text, "Q1 REFUSED \(reason)\n", name)
			XCTAssertEqual(status, 0, name)
			XCTAssertEqual(Array(signalled.prefix(signals.count)), signals, name)
			assertNeverRan(name)
			XCTAssertEqual(openFileCount(), files, name)
		}
	}

	/// The answers of the system while the guardian ends, and how often the bridge looked before it was made to stop.
	private func ending(_ answers: [Int32], signals: Int32 = 0, _ bridge: (StoppedGuardianSystem) -> (text: String, status: Int32))
		-> (text: String, status: Int32, kills: Int, looks: Int) {
		begin()
		var kills = 0, looks = 0, pauses = 0
		let wait = system.wait, identity = system.identity
		var seen = 0
		system.identity = { seen += 1; return seen == 1 ? identity($0) : nil }
		let signal = system.signal
		system.signal = { child, number in
			kills += 1
			_ = signal(child, number)
			errno = signals
			return signals == 0 ? 0 : -1
		}
		system.wait = { child in
			looks += 1
			guard looks <= answers.count else { usleep(LauncherTimings.testFastPoll.microseconds); return wait(child) }
			errno = answers[looks - 1]
			return answers[looks - 1] == 0 ? 0 : -1
		}
		system.pause = { _ in pauses += 1; return pauses < 500 && !(answers.last == ECHILD && pauses == 5) }
		let (text, status) = bridge(system)
		if answers.last == ECHILD { while waitpid(child, nil, 0) == -1 && errno == EINTR {} }
		return (text, status, kills, looks)
	}

	func testAGuardianIsWaitedForUntilItIsReallyGone() {
		var end = ending([0, EINTR, 0], program)
		XCTAssertEqual(end.text, "V1 REFUSED \(ESTALE)\n")
		XCTAssertEqual(end.status, 0)
		XCTAssertGreaterThanOrEqual(end.looks, 4)
		XCTAssertEqual(end.kills, end.looks)
		end = ending([0, 0], signals: EPERM, program)
		XCTAssertEqual(end.text, "V1 PENDING \(EPERM)\nV1 REFUSED \(ESTALE)\n", "a signal refused is said once")
		end = ending([EINVAL, 0], program)
		XCTAssertEqual(end.text, "V1 PENDING \(EINVAL)\nV1 REFUSED \(ESTALE)\n")
		end = ending([0, EINTR, 0], query)
		XCTAssertEqual(end.text, "Q1 REFUSED \(ESTALE)\n")
		XCTAssertGreaterThanOrEqual(end.looks, 4)
	}

	/// Its number may be another process's by now: it is neither signalled again nor said to be gone.
	func testAGuardianTakenByAnotherIsLeftAlone() {
		var end = ending([0, ECHILD], program)
		XCTAssertEqual(end.text, "V1 PENDING \(ECHILD)\n")
		XCTAssertEqual([end.kills, end.looks], [2, 2])
		XCTAssertEqual(end.status, 70)
		end = ending([0, ECHILD], query)
		XCTAssertEqual(end.text, "")
		XCTAssertEqual([end.kills, end.looks], [2, 2])
		XCTAssertEqual(end.status, 70)
	}
}
