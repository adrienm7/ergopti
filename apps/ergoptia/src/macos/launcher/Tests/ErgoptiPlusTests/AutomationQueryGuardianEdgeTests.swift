// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryGuardianEdgeTests.swift

// ==============================================================================
// MODULE: Automation Query Guardian Edge Tests
// DESCRIPTION:
// The guardian of a Shortcuts question, and the bridge above it, each a process of
// its own: a query that outlives its first stop, an answer whose writer is still
// there, a caller that no longer listens, and the processor left alone meanwhile.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryGuardianEdgeTests: XCTestCase {
	private var folder: URL!

	/// A child that died early must fail its test, not end this process by a pipe's signal.
	override func setUpWithError() throws { _ = Darwin.signal(SIGPIPE, SIG_IGN); folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	/// The guardian, with this script as the process that asks macOS.
	private func held(_ script: String) throws -> LauncherRoleProcess {
		let program = path("role")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + script + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return try LauncherRoleProcess(["--automation-query-guardian", "discover", "19"], named: program)
	}
	/// Starts a held query and gives all it says after the order, without the word it waits.
	private func answered(_ script: String, line: UInt = #line) throws -> [String] {
		let guardian = try held(script)
		defer { guardian.end() }
		XCTAssertEqual(guardian.next(), "Q1 HELD", line: line)
		guardian.say("ACTIVATE\n")
		let said = guardian.rest().filter { $0 != "Q1 PENDING 0" }
		XCTAssertEqual(guardian.exit(), 0, line: line)
		return said
	}
	private func waitFor(_ name: String) {
		let deadline = Date(timeIntervalSinceNow: 10)
		while !FileManager.default.fileExists(atPath: path(name)) && Date() < deadline { usleep(LauncherTimings.testPoll.microseconds) }
		XCTAssertTrue(FileManager.default.fileExists(atPath: path(name)), name)
	}
	private func quickly<Value>(line: UInt = #line, _ run: () throws -> Value) rethrows -> Value {
		let began = ProcessInfo.processInfo.systemUptime
		let value = try run()
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10, "it does not wait for the end of its time", line: line)
		return value
	}

	/// A query that lasts past the request to stop it is told as awaited, once.
	func testAQueryThatOutlivesItsFirstStopIsSaidToBePendingOnce() throws {
		let guardian = try held("trap '' TERM; echo > started; exec sleep 60")
		XCTAssertEqual(guardian.next(), "Q1 HELD")
		guardian.say("ACTIVATE\n")
		waitFor("started")
		guardian.say("CANCEL\n")
		XCTAssertEqual(guardian.rest(), ["Q1 PENDING 0", "Q1 RETIRED 137"])
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	func testASecondOrderEndsARunningQueryAtOnce() throws {
		let guardian = try held("echo > started; exec sleep 60")
		XCTAssertEqual(guardian.next(), "Q1 HELD")
		guardian.say("ACTIVATE\n")
		waitFor("started")
		guardian.say("ACTIVATE\n")
		let said = quickly { guardian.rest() }
		XCTAssertNotEqual(said.last, "Q1 RETIRED 0")
		XCTAssertEqual(said.last?.hasPrefix("Q1 RETIRED "), true)
		guardian.end()
	}

	func testAnInterfaceThatLeavesEndsARunningQueryAtOnce() throws {
		let guardian = try held("echo > started; exec sleep 60")
		XCTAssertEqual(guardian.next(), "Q1 HELD")
		guardian.say("ACTIVATE\n")
		waitFor("started")
		guardian.hangUp()
		XCTAssertEqual(quickly { guardian.rest() }.last?.hasPrefix("Q1 RETIRED "), true)
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	/// An order that arrives in two pieces is one order.
	func testAnOrderInPiecesIsRead() throws {
		let guardian = try held("printf x")
		XCTAssertEqual(guardian.next(), "Q1 HELD")
		guardian.say("ACTIVATE")
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		guardian.say("\n")
		XCTAssertEqual(quickly { guardian.rest() }, ["Q1 DATA eA==", "Q1 RETIRED 0"])
		guardian.end()
	}

	func testOneByteOfComplaintDropsTheAnswer() throws {
		let said = try answered("printf x; printf e >&2")
		XCTAssertEqual(said, ["Q1 RETIRED 0"])
	}

	/// A helper that left the query's group and still holds a stream: the answer may not be whole.
	func testAnAnswerWhoseWriterIsStillThereIsDropped() throws {
		for held in ["2>/dev/null", ">/dev/null"] {
			let script = "LC_ALL=C /usr/bin/perl -MPOSIX -e 'setsid(); sleep 4' \(held) & printf x; sleep 0.3"
			XCTAssertEqual(try quickly { try answered(script) }, ["Q1 RETIRED 0"], held)
		}
	}

	/// What the query wrote before it left is read to the end, however late the guardian looks.
	func testAnAnswerLeftInThePipeIsReadWhole() throws {
		let guardian = try held("echo > started; while [ ! -e go ]; do sleep 0.02; done; head -c 40000 /dev/zero | tr '\\0' A; echo > written")
		XCTAssertEqual(guardian.next(), "Q1 HELD")
		guardian.say("ACTIVATE\n")
		waitFor("started")
		XCTAssertEqual(kill(guardian.process, SIGSTOP), 0)
		XCTAssertTrue(FileManager.default.createFile(atPath: path("go"), contents: Data()))
		waitFor("written")
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		XCTAssertEqual(kill(guardian.process, SIGCONT), 0)
		XCTAssertEqual(guardian.rest(), ["Q1 DATA " + Data(repeating: 65, count: 40_000).base64EncodedString(), "Q1 RETIRED 0"])
		guardian.end()
	}

	/// A caller that ignores the death of its children hands that on: the guardian takes it back.
	func testTheQueryIsCollectedThoughTheCallerIgnoresItsChildren() throws {
		let was = Darwin.signal(SIGCHLD, SIG_IGN)
		let started = Result { try held("printf x") }
		_ = Darwin.signal(SIGCHLD, was)
		let guardian = try started.get()
		XCTAssertEqual(guardian.next(), "Q1 HELD")
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["Q1 DATA eA==", "Q1 RETIRED 0"])
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	func testAGuardianNobodyCanHearEndsTheHeldQueryAtOnce() throws {
		let was = Darwin.signal(SIGPIPE, SIG_DFL)
		let started = Result { try held("printf x") }
		_ = Darwin.signal(SIGPIPE, was)
		let guardian = try started.get()
		guardian.stopListening()
		XCTAssertEqual(quickly { guardian.exit() }, 74)
		guardian.end()
	}

	func testAnAnswerNobodyCanHearIsAFailure() throws {
		let guardian = try held("while [ ! -e go ]; do sleep 0.02; done; printf x")
		XCTAssertEqual(guardian.next(), "Q1 HELD")
		guardian.say("ACTIVATE\n")
		guardian.stopListening()
		XCTAssertTrue(FileManager.default.createFile(atPath: path("go"), contents: Data()))
		XCTAssertEqual(guardian.exit(), 74)
		guardian.end()
	}

	func testAnInputThatCannotBeReadEndsTheHeldQueryAtOnce() throws {
		let role = path("role")
		try "#!/bin/sh\nexit 0\n".write(toFile: role, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(role, 0o755), 0)
		let program = try OwnedProgramForwardingTests.launcherExecutable().path
		var actions: posix_spawn_file_actions_t?, child: pid_t = 0
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		XCTAssertEqual(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_WRONLY, 0), 0)
		XCTAssertEqual(posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, path("said"), O_WRONLY | O_CREAT, 0o600), 0)
		var argv: [UnsafeMutablePointer<CChar>?] = [strdup(role), strdup("--automation-query-guardian"), strdup("discover"), strdup("19"), nil]
		var envp: [UnsafeMutablePointer<CChar>?] = ProcessInfo.processInfo.environment.map { strdup($0.key + "=" + $0.value) } + [nil]
		defer { (argv + envp).forEach { free($0) } }
		XCTAssertEqual(posix_spawn(&child, program, &actions, nil, &argv, &envp), 0)
		guard child > 0 else { return }
		var status: Int32 = 0, collected = false
		let deadline = Date(timeIntervalSinceNow: 10)
		while !collected && Date() < deadline {
			collected = waitpid(child, &status, WNOHANG) == child
			if !collected { usleep(LauncherTimings.testPoll.microseconds) }
		}
		if !collected {
			kill(child, SIGKILL)
			while waitpid(child, &status, 0) == -1 && errno == EINTR {}
		}
		XCTAssertTrue(collected, "it ends long before the twenty seconds of a question")
		XCTAssertEqual(try String(contentsOfFile: path("said"), encoding: .utf8).split(separator: "\n").first, "Q1 HELD")
	}

	/// With no room for one of its two pipes the guardian says so, whichever it is.
	func testNoRoomForAPipeIsRefused() throws {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var answers: [[String]] = []
		for limit in 4...8 {
			let program = path("role")
			try "#!/bin/sh\nexit 0\n".write(toFile: program, atomically: true, encoding: .utf8)
			XCTAssertEqual(chmod(program, 0o755), 0)
			var small = former
			small.rlim_cur = rlim_t(limit)
			// The child inherits the limit; this process keeps the files it already holds.
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &small), 0)
			var actions: posix_spawn_file_actions_t?, child: pid_t = 0
			_ = posix_spawn_file_actions_init(&actions)
			_ = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
			_ = posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, path("said"), O_WRONLY | O_CREAT | O_TRUNC, 0o600)
			_ = posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
			var argv: [UnsafeMutablePointer<CChar>?] = [strdup(program), strdup("--automation-query-guardian"), strdup("discover"), strdup("19"), nil]
			var envp: [UnsafeMutablePointer<CChar>?] = ProcessInfo.processInfo.environment.map { strdup($0.key + "=" + $0.value) } + [nil]
			let spawned = posix_spawn(&child, try OwnedProgramForwardingTests.launcherExecutable().path, &actions, nil, &argv, &envp)
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			posix_spawn_file_actions_destroy(&actions)
			(argv + envp).forEach { free($0) }
			guard spawned == 0 else { continue }
			var status: Int32 = 0
			while waitpid(child, &status, 0) == -1 && errno == EINTR {}
			let said = (try? String(contentsOfFile: path("said"), encoding: .utf8)) ?? ""
			answers.append(said.split(separator: "\n").map(String.init))
		}
		XCTAssertTrue(answers.contains(["Q1 REFUSED \(EIO)"]), "\(answers)")
	}

	// =============================================
	// ===== 1.1) The processor while it waits =====
	// =============================================

	private func childrenSeconds() -> Double {
		var usage = tms()
		_ = times(&usage)
		return Double(usage.tms_cutime + usage.tms_cstime) / Double(sysconf(_SC_CLK_TCK))
	}

	func testItWaitsWithoutBurningTheProcessor() throws {
		for (name, script) in [("a held query", "printf x"), ("a query that closed its answer", "exec >&-; sleep 3")] {
			let before = childrenSeconds()
			let guardian = try held(script)
			XCTAssertEqual(guardian.next(), "Q1 HELD")
			if name == "a held query" { for _ in 0..<30 { usleep(LauncherTimings.testCensusPoll.microseconds) } }
			guardian.say("ACTIVATE\n")
			XCTAssertEqual(guardian.rest().last, "Q1 RETIRED 0", name)
			XCTAssertEqual(guardian.exit(), 0, name)
			XCTAssertLessThan(childrenSeconds() - before, 1.5, name)
			guardian.end()
		}
	}

	// ==================================================
	// ===== 1.2) The bridge as a process of its own =====
	// ==================================================

	private func bridge() throws -> LauncherRoleProcess {
		try LauncherRoleProcess(["--automation-query-worker", "fixture", "19"])
	}
	private func setupTold(_ said: [String]) -> [String] { said.filter { !$0.hasPrefix("Q1 SETUP ") } }

	/// The whole chain: bridge, guardian and the process that would ask macOS.
	func testTheBridgeOutlivesTheSignalsThatWouldDropItsQuery() throws {
		let kinds = [SIGTERM, SIGINT, SIGPIPE]
		// The child starts with the system's own answers; this process has its back at once.
		let before = kinds.map { Darwin.signal($0, SIG_DFL) }
		let started = Result { try bridge() }
		for (kind, was) in zip(kinds, before) { _ = Darwin.signal(kind, was) }
		let running = try started.get()
		XCTAssertEqual(running.next(), "Q1 HELD")
		for kind in kinds { XCTAssertEqual(kill(running.process, kind), 0) }
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		running.say("ACTIVATE\n")
		let said = setupTold(running.rest())
		XCTAssertEqual(said.first?.hasPrefix("Q1 DATA "), true, "\(said)")
		XCTAssertEqual(said.last, "Q1 RETIRED 0")
		XCTAssertEqual(running.exit(), 0)
		running.end()
	}

	func testABridgeNobodyCanHearSaysSoByItsExit() throws {
		let was = Darwin.signal(SIGPIPE, SIG_DFL)
		let started = Result { try bridge() }
		_ = Darwin.signal(SIGPIPE, was)
		let running = try started.get()
		running.stopListening()
		XCTAssertEqual(quickly { running.exit() }, 74)
		running.end()
	}
}
