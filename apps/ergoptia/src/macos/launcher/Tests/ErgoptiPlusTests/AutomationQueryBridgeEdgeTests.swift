// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/AutomationQueryBridgeEdgeTests.swift

// ==============================================================================
// MODULE: Automation Query Bridge Edge Tests
// DESCRIPTION:
// The bridge of a Shortcuts question when something around it fails: a stream
// that cannot be read or written, no room for a pipe, a guardian that stops
// listening or answers late. It gives no list and it ends at once.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class AutomationQueryBridgeEdgeTests: XCTestCase {
	private typealias Worker = OwnedAutomationQueryWorker
	private var folder: URL!, system = OwnedAutomationQueryWorker.BridgeSystem(), files = 0
	private var prepare: () -> Void = {}
	private let data = "Q1 DATA " + Data("{\"nonce\":19,\"operation\":\"discover\",\"version\":1}".utf8).base64EncodedString()

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		_ = Darwin.signal(SIGPIPE, SIG_IGN)
		files = openFileCount()
		system = .init(); prepare = {}
		system.image = { [unowned self] _ in self.prepare(); return (current: { true }, matches: { _ in true }) }
	}
	override func tearDownWithError() throws {
		XCTAssertEqual(openFileCount(), files, "every pipe is closed again")
		try FileManager.default.removeItem(at: folder)
	}
	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }

	/// Runs the bridge in this process, with a script as its guardian.
	private func bridge(_ script: String, _ words: String = "ACTIVATE\n", operation: String = "discover", hangsUp: Bool = false,
		react: @escaping (String) -> String? = { _ in nil }) throws -> (said: [String], exit: Int32) {
		let program = path("guardian")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\nperl -e 'use Fcntl; fcntl(STDIN, F_SETFL, 0) or die'\n" + script + "\n")
			.write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		let ended = inProcessRole(words, hangsUp: hangsUp, react: react) {
			Worker.runBridge(arguments: [program, "--automation-query-worker", operation, "19"], self.system)
		}
		XCTAssertEqual(waitpid(-1, nil, WNOHANG), -1, "no child is left")
		return ended
	}
	/// The same, ending long before the twenty seconds a question is given.
	private func quickly(line: UInt = #line, _ run: () throws -> (said: [String], exit: Int32)) rethrows -> (said: [String], exit: Int32) {
		let began = ProcessInfo.processInfo.systemUptime
		let ended = try run()
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10, "it does not wait for the end of its time", line: line)
		return ended
	}
	private func assertEnds(_ said: [String], _ exit: Int32, _ ended: (said: [String], exit: Int32), line: UInt = #line) {
		XCTAssertEqual(ended.said, said, line: line)
		XCTAssertEqual(ended.exit, exit, line: line)
	}
	private var answer: String { "printf '\(data)\\nQ1 RETIRED 0\\n'" }
	private let none = ["Q1 HELD", "Q1 RETIRED 0"]

	func testAListNobodyOrderedIsNotGiven() throws {
		assertEnds(none, 0, try bridge("echo 'Q1 HELD'; sleep 0.3; \(answer)", ""))
	}

	func testAWordAfterTheOrderWasPassedWithholdsTheList() throws {
		assertEnds(none, 0, try bridge("echo 'Q1 HELD'; read -r word; sleep 0.5; \(answer)", react: { $0 == "Q1 HELD\n" ? "CANCEL\n" : nil }))
	}

	func testAGuardianThatStoppedListeningGivesNoList() throws {
		let script = "exec <&-; echo 'Q1 HELD'; sleep 0.5; \(answer)"
		assertEnds(none, 0, try bridge(script, "", react: { $0 == "Q1 HELD\n" ? "ACTIVATE\n" : nil }))
	}

	func testAnInterfaceThatCannotBeReadEndsTheQuestionAtOnce() throws {
		prepare = {
			let unreadable = open("/dev/null", O_WRONLY | O_CLOEXEC)
			XCTAssertEqual(dup2(unreadable, STDIN_FILENO), STDIN_FILENO)
			Darwin.close(unreadable)
		}
		assertEnds(none, 0, try quickly { try bridge("echo 'Q1 HELD'; cat >/dev/null; \(answer)") })
	}

	func testALineTooLongForAnOrderEndsTheQuestionAtOnce() throws {
		assertEnds(none, 0, try quickly { try bridge("echo 'Q1 HELD'; cat >/dev/null; \(answer)", String(repeating: "A", count: 33)) })
	}

	func testAGuardianThatClosesItsAnswerIsLetGo() throws {
		let script = "echo 'Q1 HELD'; read -r word; \(answer); exec >&-; cat >/dev/null"
		assertEnds(["Q1 HELD", data, "Q1 RETIRED 0"], 0, try quickly { try bridge(script) })
	}

	func testAWrongWordOfTheGuardianEndsItsOrdersAtOnce() throws {
		let script = "echo 'Q1 HELD'; read -r word; echo 'Q1 GONE'; cat >/dev/null; echo 'Q1 RETIRED 0'"
		assertEnds(["Q1 HELD"], 70, try quickly { try bridge(script) })
	}

	func testWordsAfterTheGuardianLeftStillCount() throws {
		let script = "echo 'Q1 HELD'; read -r word; (sleep 0.5; echo junk) & \(answer)"
		assertEnds(["Q1 HELD"], 70, try bridge(script))
	}

	func testAnInterfaceThatCannotBeToldEndsTheQuestionAtOnce() throws {
		prepare = {
			let readOnly = open("/dev/null", O_RDONLY | O_CLOEXEC)
			XCTAssertEqual(dup2(readOnly, STDOUT_FILENO), STDOUT_FILENO)
			Darwin.close(readOnly)
		}
		assertEnds([], 74, try quickly { try bridge("echo 'Q1 HELD'; cat >/dev/null; echo 'Q1 RETIRED 0'") })
	}

	func testAListThatCannotBeToldIsAFailure() throws {
		let script = "echo 'Q1 HELD'; read -r word; while [ ! -e go ]; do sleep 0.02; done; \(answer)"
		let ended = try bridge(script, react: { said in
			guard said == "Q1 HELD\n" else { return nil }
			let readOnly = open("/dev/null", O_RDONLY | O_CLOEXEC)
			XCTAssertEqual(dup2(readOnly, STDOUT_FILENO), STDOUT_FILENO)
			Darwin.close(readOnly)
			XCTAssertTrue(FileManager.default.createFile(atPath: self.path("go"), contents: Data()))
			return nil
		})
		assertEnds(["Q1 HELD"], 74, ended)
	}

	func testTheGuardiansEndIsReadThoughTheCallerIgnoresItsChildren() throws {
		let was = Darwin.signal(SIGCHLD, SIG_IGN)
		defer { _ = Darwin.signal(SIGCHLD, was) }
		assertEnds(["Q1 HELD", data, "Q1 RETIRED 0"], 0, try quickly { try bridge("echo 'Q1 HELD'; read -r word; \(answer)") })
	}

	/// Its guardian's complaints are dropped: they have somewhere to go, and it is not here.
	func testTheGuardiansComplaintsReachNobody() throws {
		let saved = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 10)
		let file = open(path("errors"), O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
		XCTAssertEqual(dup2(file, STDERR_FILENO), STDERR_FILENO)
		let ended = Result { try bridge("echo probe >&2 || exit 9; echo 'Q1 HELD'; read -r word; \(answer)") }
		XCTAssertEqual(dup2(saved, STDERR_FILENO), STDERR_FILENO)
		Darwin.close(saved); Darwin.close(file)
		assertEnds(["Q1 HELD", data, "Q1 RETIRED 0"], 0, try ended.get())
		XCTAssertFalse(try String(contentsOfFile: path("errors"), encoding: .utf8).contains("probe"))
	}

	func testTheFactsOfATestSetupAreToldBeforeItsRefusal() throws {
		let fact = "Q1 SETUP getsid 1 0 1 0 0 0 0 1 0 1 0"
		assertEnds([fact, "Q1 REFUSED 1"], 0, try bridge("printf '\(fact)\\nQ1 REFUSED 1\\n'", operation: "fixture"))
	}

	// ===================================
	// ===== 1.1) No room, no pipes =====
	// ===================================

	/// Runs the bridge with room for this many more descriptors once it starts.
	private func squeezed(room: Int) throws -> (said: [String], exit: Int32) {
		var former = rlimit(), fillers: [Int32] = []
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		prepare = {
			var small = former
			small.rlim_cur = 256
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &small), 0)
			while true {
				let descriptor = open("/dev/null", O_RDONLY | O_CLOEXEC)
				if descriptor < 0 { break }
				fillers.append(descriptor)
			}
			for _ in 0..<min(room, fillers.count) { Darwin.close(fillers.removeLast()) }
		}
		system.guardian.identity = { _ in LeaseExecutableIdentity.capture(at: "/bin/sh") }
		let ended = try bridge("echo 'Q1 HELD'")
		for descriptor in fillers { Darwin.close(descriptor) }
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
		return ended
	}

	func testNoRoomForASecondPipeIsRefusedAndLeavesNothing() throws {
		assertEnds(["Q1 REFUSED \(EIO)"], 0, try squeezed(room: 2))
	}

	/// A pipe that took the place of a standard stream would be read as that stream.
	func testAPipeInThePlaceOfAStandardStreamIsRefused() throws {
		let saved = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 10)
		prepare = { Darwin.close(STDERR_FILENO) }
		let ended = Result { try bridge("echo 'Q1 HELD'") }
		XCTAssertEqual(dup2(saved, STDERR_FILENO), STDERR_FILENO)
		Darwin.close(saved)
		assertEnds(["Q1 REFUSED \(EBADF)"], 0, try ended.get())
	}

	// =============================================
	// ===== 1.2) The processor while it waits =====
	// =============================================

	private func ownSeconds() -> Double {
		var usage = tms()
		_ = times(&usage)
		return Double(usage.tms_utime + usage.tms_stime) / Double(sysconf(_SC_CLK_TCK))
	}

	func testItWaitsWithoutBurningTheProcessor() throws {
		for (name, script, hangsUp) in [
			("for its guardian", "echo 'Q1 HELD'; read -r word; sleep 3; echo 'Q1 RETIRED 0'", false),
			("once the interface left", "echo 'Q1 HELD'; sleep 3; echo 'Q1 RETIRED 0'", true),
			("once the answer is closed", "echo 'Q1 HELD'; read -r word; echo 'Q1 RETIRED 0'; exec >&-; sleep 3", false),
		] {
			let before = ownSeconds()
			assertEnds(none, 0, try bridge(script, hangsUp ? "" : "ACTIVATE\n", hangsUp: hangsUp))
			XCTAssertLessThan(ownSeconds() - before, 1.5, name)
		}
	}
}
