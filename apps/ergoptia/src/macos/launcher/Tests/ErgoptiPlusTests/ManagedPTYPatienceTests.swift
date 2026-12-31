// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYPatienceTests.swift

// ==============================================================================
// MODULE: Managed PTY Patience Tests
// DESCRIPTION:
// The worker that stands between the driver and an installer's guardian, asked in
// this process: interrupted waits, budgets to the last thousandth, a guardian
// taken by another waiter, and what it closes once it is done.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYPatienceTests: XCTestCase {
	private var folder: URL!
	private var receipt: String { path("receipt") }
	private let idle: TimeInterval = 0.8
	private let stops = [SIGTERM, SIGINT, SIGHUP, SIGPIPE]
	private var formerSignals: [sigaction] = []

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("pty-patience-" + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		// The worker ignores the signals that stop a process, for the whole process.
		formerSignals = stops.map { number in
			var former = sigaction()
			XCTAssertEqual(sigaction(number, nil, &former), 0)
			return former
		}
		signal(SIGPIPE, SIG_IGN)
	}
	override func tearDownWithError() throws {
		for (number, former) in zip(stops, formerSignals) {
			var action = former
			XCTAssertEqual(sigaction(number, &action, nil), 0)
		}
		try FileManager.default.removeItem(at: folder)
	}

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func fields(milliseconds: Int) -> [String: Any] {
		["version": 1, "source_path": "/installer.sh", "source_sha256": String(repeating: "0", count: 64), "environment": [[String]](),
			"timeout_ms": milliseconds, "receipt_path": receipt, "nonce": "a"]
	}
	private func line(milliseconds: Int = 20_000) throws -> Data {
		try JSONSerialization.data(withJSONObject: fields(milliseconds: milliseconds))
	}
	/// A guardian that reads its two lines, then behaves like this script.
	private func script(_ body: String) throws -> String {
		let program = path("guardian")
		try ("#!/bin/bash\ncd \"$(dirname \"$0\")\"\nread -r request <&3; read -r clock <&3\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		unlink(receipt)
		XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
		return program
	}
	private func bridge(_ program: String, milliseconds: Int = 20_000, started: TimeInterval = ProcessInfo.processInfo.systemUptime,
						_ system: StoppedGuardianSystem = StoppedGuardianSystem()) throws -> Int32 {
		let opened = try XCTUnwrap(ManagedPTYReceipt(receipt)), bytes = try line(milliseconds: milliseconds)
		defer { Darwin.close(opened.descriptor) }
		return ManagedPTYWorker.bridge(executable: program, input: bytes, request: try XCTUnwrap(ManagedPTYRequest.parse(bytes)), receipt: opened,
			started: started, parent: getppid(), latch: ManagedPTYSignalLatch(), system)
	}
	/// Runs `body` with a pipe as its standard input, given the end to write on.
	private func withInput<Answer>(_ body: (Int32) throws -> Answer) throws -> Answer {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		HeldDescriptor.replace(STDIN_FILENO, by: ends[0])
		defer {
			HeldDescriptor.replace(STDIN_FILENO, by: saved)
			Darwin.close(ends[1])
		}
		return try body(ends[1])
	}
	private func send(_ data: Data, to end: Int32) { _ = data.withUnsafeBytes { Darwin.write(end, $0.baseAddress!, data.count) } }

	// MARK: - The request

	func testAnInterruptedWaitForTheRequestGoesOn() throws {
		let program = try script("echo 'RETIRED 0 0 1 1 1' >&3"), words = try line() + Data([10])
		let status = try withInput { end in
			try InterruptedCall.during { ManagedPTYWorker.run(arguments: [program, ManagedPTYWorker.flag, "20000"]) } release: { self.send(words, to: end) }
		}
		XCTAssertEqual(status, 0)
		XCTAssertNotEqual(text("receipt"), "")
		XCTAssertFalse(HeldDescriptor.isOpen(receipt), "the receipt is closed with the role")
	}

	/// A wait the system refuses reads nothing: what is there may belong to a later reader.
	func testAWaitTheSystemRefusesReadsNothing() throws {
		let program = try script("exit 0")
		// Whatever this program opens on its first use is open before nothing may be.
		XCTAssertEqual(ManagedPTYWorker.run(arguments: [program]), 64)
		let left: Int = try withInput { end in
			send(Data("ab\n".utf8), to: end)
			let status = DescriptorLimit.none { ManagedPTYWorker.run(arguments: [program, ManagedPTYWorker.flag, "20000"]) }
			XCTAssertEqual(status, 64)
			_ = ManagedPTYWorker.nonblocking(STDIN_FILENO)
			var bytes = [UInt8](repeating: 0, count: 8)
			return Darwin.read(STDIN_FILENO, &bytes, bytes.count)
		}
		XCTAssertEqual(left, 3)
	}

	func testARequestThatComesLaterIsWaitedFor() throws {
		let program = try script("echo 'RETIRED 0 0 1 1 1' >&3"), words = try line() + Data([10])
		let status = try withInput { end -> Int32 in
			Thread.detachNewThread { usleep(LauncherTimings.testCensusPoll.microseconds); self.send(words, to: end) }
			return ManagedPTYWorker.run(arguments: [program, ManagedPTYWorker.flag, "20000"])
		}
		XCTAssertEqual(status, 0)
	}

	/// An input that has ended, or that nobody can read, is refused at once and not at the end of the budget.
	func testAnInputWithoutARequestIsRefusedAtOnce() throws {
		let program = try script("exit 0"), begun = ProcessInfo.processInfo.systemUptime
		let role = { ManagedPTYWorker.run(arguments: [program, ManagedPTYWorker.flag, "20000"]) }
		let ended: Int32 = try withInput { end in
			let theirs = fcntl(end, F_DUPFD_CLOEXEC, 10)
			Darwin.close(end)
			// The number stays taken, so that closing it again closes nothing else.
			XCTAssertEqual(dup2(STDIN_FILENO, end), end)
			return try InterruptedCall.during(role) { Darwin.close(theirs) }
		}
		XCTAssertEqual(ended, 64)
		let place = Darwin.open(folder.path, O_RDONLY | O_CLOEXEC)
		let unread: Int32 = try withInput { _ in HeldDescriptor.replace(STDIN_FILENO, by: place); return role() }
		XCTAssertEqual(unread, 64)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - begun, 10)
	}

	func testARequestOfTheWholeLimitIsRead() throws {
		let program = try script("echo 'RETIRED 0 0 1 1 1' >&3"), words = try line()
		for (size, status) in [(65_536, Int32(0)), (65_537, 64)] {
			let role = try LauncherRoleProcess([ManagedPTYWorker.flag, "20000"], named: program)
			role.say(String(decoding: words, as: UTF8.self) + String(repeating: " ", count: size - words.count) + "\n")
			XCTAssertEqual(role.exit(), status, "\(size)")
			role.end()
			_ = try script("echo 'RETIRED 0 0 1 1 1' >&3")
		}
	}

	func testABudgetIsAWholeNumberThatTheSystemCanWait() throws {
		for (budget, status) in [("0", Int32(64)), ("-1", 64), ("1", 74), (String(Int32.max), 74), (String(Int(Int32.max) + 1), 64)] {
			let role = try LauncherRoleProcess(["--managed-pty-guardian", budget], socket: true)
			role.hangUp()
			XCTAssertEqual(role.exit(), status, budget)
			role.end()
		}
	}

	// MARK: - The guardian's end

	func testAnInterruptedWaitForTheGuardiansEndGoesOn() throws {
		let program = try script("echo 'RETIRED 0 0 1 1 1' >&3; until [ -e go ]; do sleep 0.01; done")
		let go = path("go")
		let status = try InterruptedCall.during { try bridge(program) } release: { _ = FileManager.default.createFile(atPath: go, contents: nil) }
		XCTAssertEqual(status, 0)
	}

	/// Whoever took the guardian's end also took the only proof that it ended well.
	func testAGuardianTakenByAnotherWaiterProvesNothing() throws {
		let program = path("guardian")
		_ = try script("")
		try "#!/bin/bash\n(sleep 1) &\necho 'RETIRED 0 0 1 1 1' >&3\n".write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		var system = StoppedGuardianSystem()
		system.signal = { child, number in
			let sent = Darwin.kill(child, number)
			var status: Int32 = 0
			XCTAssertEqual(waitpid(child, &status, 0), child)
			return sent
		}
		XCTAssertEqual(try bridge(program, system), 74)
		XCTAssertEqual(text("receipt"), "")
	}

	/// Its side stays open until its guardian is gone: an early hang-up would be a stop.
	/// A Mac's shell gives a hang-up and a time that ran out the same status: only the seconds tell them apart.
	func testAGuardianThatHasEndedIsNotHungUpOn() throws {
		let program = try script("echo 'RETIRED 0 0 1 1 1' >&3; SECONDS=0; read -r -t 2 word <&3; [ $SECONDS -ge 2 ] || exit 3")
		XCTAssertEqual(try bridge(program), 0)
	}

	/// Nothing of a guardian that is not the one started may stay: neither itself, nor its socket.
	func testAGuardianReplacedBeforeItRunsIsEndedAndForgotten() throws {
		let program = try script("echo ran > ran"), files = steadyOpenFileCount()
		var ended: Int32 = 0
		while waitpid(-1, &ended, WNOHANG) > 0 {}
		for (index, other) in [nil, LeaseExecutableIdentity.parse(device: "1", inode: "1")].enumerated() {
			var system = StoppedGuardianSystem(), looks = 0
			system.identity = { looks += 1; errno = EINTR; return looks == 1 ? LeaseExecutableIdentity.capture(at: $0) : other }
			XCTAssertEqual(try bridge(program, system), 74, "\(index)")
			// A child nobody waited for would show here; those other tests left running do not.
			var status: Int32 = 0
			usleep(LauncherTimings.testCensusPoll.microseconds)
			XCTAssertLessThanOrEqual(waitpid(-1, &status, WNOHANG), 0, "no ended child is left: \(index)")
			assertOpenFiles(comeBackTo: files, "\(index)")
		}
		XCTAssertNil(text("ran"))
		XCTAssertEqual(text("receipt"), "")
	}

	/// 128 is a status a program may choose: no signal has the number zero.
	func testASilentInstallerThatLeftWith128IsNotSaidKilled() throws {
		let role = try LauncherRoleProcess([ManagedPTYWorker.flag, "20000"], named: try script("echo 'RETIRED 128 128 1 0 12' >&3"), errors: path("errors"))
		role.say(String(decoding: try line(), as: UTF8.self) + "\n")
		XCTAssertEqual(role.exit(), 128)
		role.end()
		XCTAssertEqual(text("errors")?.contains("The installer exited 128 12 ms after it started"), true, text("errors") ?? "")
	}

	/// What follows the guardian's last word in the same breath is not read.
	func testNothingIsReadAfterTheGuardiansLastWord() throws {
		let program = try script("printf 'RETIRED 0 0 1 1 1\\n%0200d' 0 >&3")
		XCTAssertEqual(try bridge(program), 0)
	}

	func testABridgeSleepsUntilItsGuardianSpeaks() throws {
		let program = try script("sleep \(idle); echo 'RETIRED 0 0 1 1 1' >&3")
		let used = try ProcessorTime.ofThisThread { XCTAssertEqual(try bridge(program), 0) }
		XCTAssertLessThan(used, idle / 4)
	}

	/// The budget is eleven days: a thousandth of it is a quarter of an hour.
	func testTheBudgetIsCountedInThousandthsOfASecond() throws {
		let program = try script("sleep 0.1; echo 'RETIRED 0 0 1 1 1' >&3"), budget = 1_000_000_000
		let begun = ProcessInfo.processInfo.systemUptime - TimeInterval(budget) / 1000 + 300
		XCTAssertEqual(try bridge(program, milliseconds: budget, started: begun), 0)
	}
}
