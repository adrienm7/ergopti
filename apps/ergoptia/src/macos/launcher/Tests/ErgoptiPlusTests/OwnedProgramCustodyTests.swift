// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramCustodyTests.swift

// ==============================================================================
// MODULE: Owned Program Custody Tests
// DESCRIPTION:
// The program a driver starts, at the edges of its custody: a driver that stops
// listening, a request of the greatest length, an order given while the
// configuration is still read, and a guardian that somebody else took.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramCustodyTests: XCTestCase {
	private var folder: URL!
	private let guardianFlag = "--owned-program-guardian"

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("custody " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("config".utf8).write(to: folder.appendingPathComponent("config"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func request(_ script: String, source: String = "config") throws -> String {
		let hash = SHA256.hash(data: Data("config".utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", script, folder.path],
			"source_path": path(source), "source_sha256": hash]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	private func script(_ body: String) throws -> String {
		let program = path("guardian")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return program
	}
	private func bridge(_ program: String, _ words: String, _ system: StoppedGuardianSystem = StoppedGuardianSystem())
		-> (said: [String], exit: Int32) {
		inProcessRole(words, hangsUp: true) { OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096, system) }
	}

	// MARK: - The guardian

	/// A program that will not obey at once is said to be still there, once.
	func testAProgramSlowToLeaveIsSaidPendingOnce() throws {
		let guardian = try LauncherRoleProcess([guardianFlag], socket: true)
		guardian.say(try request("trap '' TERM; echo ran > \"$0/ran\"; while :; do sleep 0.01; done"))
		XCTAssertEqual(guardian.next(), "V1 HELD")
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.next(), "V1 ACTIVE")
		let limit = ProcessInfo.processInfo.systemUptime + 20
		while text("ran") != "ran\n" && ProcessInfo.processInfo.systemUptime < limit { usleep(LauncherTimings.testPoll.microseconds) }
		guardian.say("CANCEL\n")
		XCTAssertEqual(guardian.rest(), ["V1 PENDING 0", "V1 RETIRED \(128 + SIGKILL)"])
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	/// A driver that no longer hears cannot be told of anything: its program does not outlive that.
	func testADriverThatStopsListeningLosesItsProgram() throws {
		let guardian = try LauncherRoleProcess([guardianFlag], socket: true)
		let words = try request("echo ran > \"$0/ran\"; sleep 60")
		#if os(Linux)
		XCTAssertEqual(shutdown(guardian.control, Int32(SHUT_RD)), 0)
		guardian.say(words)
		#else
		// A Mac drops without an error what is said to a side that only stopped reading: there the driver is gone.
		guardian.say(words)
		guardian.vanish()
		#endif
		XCTAssertEqual(guardian.exit(), 0)
		XCTAssertNil(text("ran"))
		guardian.end()
	}

	/// The greatest request is six times what a program can receive, and some; a small stack makes that small.
	func testARequestIsBoundedByWhatAProgramCanReceive() throws {
		let program = try OwnedProgramForwardingTests.launcherExecutable().path
		let small = "ulimit -s 512; "
		func guardian() throws -> LauncherRoleProcess {
			try LauncherRoleProcess(["-c", small + "exec \"$0\" \(guardianFlag)", program], socket: true, at: "/bin/sh")
		}
		let shell = Process(), output = Pipe()
		shell.executableURL = URL(fileURLWithPath: "/bin/sh")
		shell.arguments = ["-c", small + "getconf ARG_MAX"]
		shell.standardOutput = output
		try shell.run()
		let answer = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		shell.waitUntilExit()
		let arguments = try XCTUnwrap(Int(answer.trimmingCharacters(in: .whitespacesAndNewlines)))
		try XCTSkipIf(arguments > 200_000, "this system keeps one size whatever the stack, and its greatest request takes minutes to read here")
		let limit = arguments * 6 + Int(PATH_MAX) * 6 + 512
		for (length, reason) in [(limit, ECANCELED), (limit + 1, EMSGSIZE)] {
			let role = try guardian()
			role.say(String(repeating: "x", count: length))
			role.hangUp()
			XCTAssertEqual(role.rest(), ["V1 REFUSED \(reason)"], "\(length) bytes")
			XCTAssertEqual(role.exit(), 0)
			role.end()
		}
		let held = try guardian()
		held.say(try request("echo ran > \"$0/ran\""))
		XCTAssertEqual(held.next(), "V1 HELD")
		held.say(String(repeating: "x", count: limit + 1))
		XCTAssertEqual(held.rest().last?.hasPrefix("V1 RETIRED "), true, "a held program is given up")
		XCTAssertEqual(held.exit(), 0)
		held.end()
		XCTAssertNil(text("ran"))
	}

	/// The configuration is long to read: the driver may change its mind meanwhile.
	func testACancellationIsHeardWhileTheConfigurationIsRead() throws {
		XCTAssertTrue(FileManager.default.createFile(atPath: path("long"), contents: nil))
		// Nothing of it is on the disk: it only takes long to read.
		XCTAssertEqual(truncate(path("long"), 8 << 30), 0)
		let guardian = try LauncherRoleProcess([guardianFlag], socket: true)
		guardian.say(try request("echo ran > \"$0/ran\"", source: "long"))
		XCTAssertEqual(guardian.next(), "V1 HELD")
		guardian.say("ACTIVATE\n")
		usleep(LauncherTimings.testCensusPoll.microseconds)
		let begun = ProcessInfo.processInfo.systemUptime
		guardian.say("CANCEL\n")
		XCTAssertEqual(guardian.rest().last?.hasPrefix("V1 RETIRED "), true)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - begun, 1.5)
		XCTAssertNil(text("ran"))
		guardian.end()
	}

	// MARK: - The bridge

	/// An order given while half of the request still waits follows it, and takes no room from what is already gone.
	func testAnOrderFollowsARequestStillOnItsWay() throws {
		let program = try script("sleep 1; cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
		let words = try request("exit 0; " + String(repeating: "abcdefgh", count: 100_000)), whole = words + "ACTIVATE\n"
		var feed: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&feed), 0)
		for end in feed { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		let writer = feed[1], reader = feed[0]
		Thread.detachNewThread {
			words.withCString { text in
				var offset = 0
				while offset < words.utf8.count, case let count = Darwin.write(writer, text + offset, words.utf8.count - offset), count > 0 { offset += count }
			}
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			_ = "ACTIVATE\n".withCString { Darwin.write(writer, $0, strlen($0)) }
			Darwin.close(writer)
		}
		let result = inProcessRole { () -> Int32 in
			HeldDescriptor.replace(STDIN_FILENO, by: reader)
			return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: words.utf8.count + 100)
		}
		XCTAssertEqual(result.said, ["V1 REFUSED 1"])
		XCTAssertEqual(result.exit, 0)
		XCTAssertTrue(text("heard") == whole, "\(text("heard")?.utf8.count ?? -1) of \(whole.utf8.count)")
	}

	func testAnInterruptedWaitForTheGuardiansEndGoesOn() throws {
		let program = try script("printf 'V1 REFUSED 1\\n' >&3; exec 3>&-; until [ -e go ]; do sleep 0.01; done"), go = path("go")
		let result = inProcessRole(hangsUp: true) {
			(try? InterruptedCall.during { OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096) }
				release: { _ = FileManager.default.createFile(atPath: go, contents: nil) }) ?? -1
		}
		XCTAssertEqual(result.exit, 0)
	}

	/// Whoever took the guardian's end also took the only proof that it ended well.
	func testAGuardianTakenByAnotherWaiterProvesNothing() throws {
		let program = try script("(sleep 1) &\nprintf 'V1 REFUSED 1\\n' >&3")
		var system = StoppedGuardianSystem()
		system.signal = { child, number in
			let sent = Darwin.kill(child, number)
			var status: Int32 = 0
			XCTAssertEqual(waitpid(child, &status, 0), child)
			return sent
		}
		XCTAssertEqual(bridge(program, "", system).exit, 70)
	}

	/// Looks at an input that has ended cost nothing, wherever its answers go.
	func testABridgeWithoutAnInputSleeps() throws {
		let program = try script("sleep 0.8; printf 'V1 REFUSED 1\\n' >&3"), nowhere = Darwin.open("/dev/null", O_RDWR | O_CLOEXEC)
		let used = ProcessorTime.ofThisThread {
			let result = inProcessRole(hangsUp: true) { () -> Int32 in
				HeldDescriptor.replace(STDOUT_FILENO, by: nowhere)
				return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096)
			}
			XCTAssertEqual(result.exit, 0)
		}
		XCTAssertLessThan(used, 0.2)
	}

	// MARK: - A guardian given up

	/// Each answer the system may give about a guardian that never ran, and what is then said and done.
	func testAGuardianThatCannotBeTakenBackIsSaidOnce() throws {
		let program = try script("exit 0")
		let cases: [(Int32, Int32, [String], Int)] = [
			(ECHILD, 0, ["V1 PENDING \(ECHILD)"], 1), (EINTR, 0, [], 3), (EPERM, 0, ["V1 PENDING \(EPERM)"], 3),
			(EINTR, ESRCH, ["V1 PENDING \(ESRCH)"], 3), (0, ESRCH, ["V1 PENDING \(ESRCH)"], 3), (0, 0, [], 3),
		]
		for (wait, signal, said, signals) in cases {
			var system = StoppedGuardianSystem(), looks = 0, sent = 0
			var child: pid_t = 0, pauses: [useconds_t] = []
			system.identity = { looks += 1; return looks == 1 ? LeaseExecutableIdentity.capture(at: $0) : nil }
			system.signal = { target, _ in child = target; sent += 1; errno = signal; return signal == 0 ? Int32(0) : -1 }
			system.wait = { _ in errno = wait; return wait == 0 ? pid_t(0) : -1 }
			system.pause = { pauses.append($0); return pauses.count < 3 }
			let result = bridge(program, "", system)
			XCTAssertEqual(result.said, said, "\(wait) \(signal)")
			XCTAssertEqual(result.exit, 70)
			XCTAssertEqual(sent, signals, "\(wait) \(signal)")
			XCTAssertEqual(pauses, [20_000, 20_000, 20_000])
			var status: Int32 = 0
			XCTAssertEqual(kill(child, SIGKILL), 0)
			XCTAssertEqual(waitpid(child, &status, 0), child)
		}
	}

	// MARK: - A receipt that was not delivered

	/// The caller's file takes no more than `room` bytes, then as many as it likes.
	private func forwarding(_ body: String, room: Int, thenMoreAfter time: useconds_t?) throws -> (said: String, exit: Int32) {
		let program = try script(body), said = path("said")
		let file = Darwin.open(said, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o600)
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		let was = Darwin.signal(SIGXFSZ, SIG_IGN), over = DispatchSemaphore(value: 0)
		let result = inProcessRole(hangsUp: true) { () -> Int32 in
			HeldDescriptor.replace(STDOUT_FILENO, by: file)
			var limit = former
			limit.rlim_cur = rlim_t(room)
			setrlimit(RLIMIT_FSIZE, &limit)
			Thread.detachNewThread {
				if let time { usleep(time); setrlimit(RLIMIT_FSIZE, &former) }
				over.signal()
			}
			defer { over.wait(); setrlimit(RLIMIT_FSIZE, &former) }
			return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096)
		}
		_ = Darwin.signal(SIGXFSZ, was)
		return (text("said") ?? "", result.exit)
	}

	func testNothingIsForwardedAfterAReceiptThatWasRefused() throws {
		let late = try forwarding("printf 'V1 HELD\\n' >&3; sleep 1; printf 'V1 RETIRED 0\\n' >&3", room: 0, thenMoreAfter: 300_000)
		XCTAssertEqual(late.said, "")
		XCTAssertEqual(late.exit, 70, "the caller never knew of the program that ended")
	}

	func testAReceiptRefusedAfterTheEndTakesTheSuccessBack() throws {
		let word = "V1 RETIRED 0\n"
		let last = try forwarding("printf 'V1 RETIRED 0\\nV1 PENDING 0\\n' >&3", room: word.utf8.count, thenMoreAfter: nil)
		XCTAssertEqual(last.said, word)
		XCTAssertEqual(last.exit, 70)
	}
}
