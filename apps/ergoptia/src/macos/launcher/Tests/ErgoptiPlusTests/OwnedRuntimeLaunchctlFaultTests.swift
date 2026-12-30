// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLaunchctlFaultTests.swift

// ==============================================================================
// MODULE: Owned Runtime Launchctl Fault Tests
// DESCRIPTION:
// The launchctl runner of the installer when things go wrong around its child:
// no standard streams, no descriptor left, a folder swapped before the start, a
// child collected by someone else, one that keeps its output open, one that
// only ends when asked. A script of the test stands for launchctl.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLaunchctlFaultTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var folder: URL!
	private var tools: URL { folder.appendingPathComponent("tools") }

	override func setUpWithError() throws {
		folder = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func program(_ script: String, in parent: URL? = nil) throws -> String {
		let path = (parent ?? tools).appendingPathComponent("program").path
		try ("#!/bin/sh\n" + script + "\n").write(toFile: path, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(path, 0o755), 0)
		return path
	}
	private func run(_ path: String, timeout: TimeInterval = 20, admission: (String, Int32) throws -> Void = { _, _ in }) throws
		-> (status: Int32, bytes: Data, timedOut: Bool) {
		try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: [], timeout: timeout, admission: admission)
	}
	private func failure(_ body: () throws -> Void) -> OwnedRuntimeInstallFailure? {
		do { try body(); return nil } catch { return error as? OwnedRuntimeInstallFailure }
	}

	func testTheProductionRunnerIsTheSystemsLaunchctlBounded() {
		let program = OwnedRuntimeCoreLaunchctl.Program()
		XCTAssertEqual(program.path, "/bin/launchctl")
		XCTAssertEqual(program.timeout, 3)
		XCTAssertTrue(program.protected)
	}

	/// The streams go away once the folder and the program are open, so the pipe takes their numbers.
	func testItRunsWithoutAnyStandardStream() throws {
		let path = try program("echo answer")
		fflush(nil)
		let saved = [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO].map { dup($0) }
		XCTAssertTrue(saved.allSatisfy { $0 > STDERR_FILENO })
		for count in [1, 2, 3] {
			var asked = 0
			let observed = try? run(path, admission: { _, _ in
				asked += 1
				if asked == 1 { (0..<Int32(count)).forEach { _ = close($0) } }
			})
			for (number, copy) in saved.enumerated() { dup2(copy, Int32(number)) }
			XCTAssertEqual(observed?.status, 0, "\(count) closed")
			XCTAssertEqual(observed.map { String(decoding: $0.bytes, as: UTF8.self) }, "answer\n", "\(count) closed")
		}
		saved.forEach { _ = close($0) }
	}

	/// Descriptors run out between the program's admission and its start, one step later each time.
	func testDescriptorsRunningOutBeforeTheStartLeaveNothingOpen() throws {
		let path = try program(":")
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		let files = openFileCount()
		var succeeded = false
		for spare in 0...8 {
			var asked = 0
			let worked = (try? run(path, admission: { _, _ in
				asked += 1
				guard asked == 1 else { return }
				let next = dup(STDIN_FILENO)
				close(next)
				var tight = former
				tight.rlim_cur = rlim_t(Int(next) + spare)
				XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
			})) != nil
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			succeeded = succeeded || worked
			XCTAssertEqual(openFileCount(), files, "\(spare) spare")
		}
		XCTAssertTrue(succeeded)
	}

	/// Every number of free descriptors up to enough: nothing is left open and nothing is admitted without a real one.
	func testTooFewDescriptorsLeaveNothingOpen() throws {
		let path = try program(":")
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		let files = openFileCount()
		let first = dup(STDIN_FILENO)
		XCTAssertGreaterThan(first, STDERR_FILENO)
		close(first)
		var succeeded = false
		for limit in Int(first)...(Int(first) + 24) {
			var tight = former
			tight.rlim_cur = rlim_t(limit)
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
			let worked = (try? run(path, admission: { _, descriptor in
				XCTAssertGreaterThan(descriptor, STDERR_FILENO, "limit \(limit)")
			})) != nil
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			succeeded = succeeded || worked
			XCTAssertEqual(openFileCount(), files, "limit \(limit)")
		}
		XCTAssertTrue(succeeded)
	}

	func testARefusalAtTheStartLeavesNothingOpen() throws {
		let path = try program(":")
		let files = openFileCount()
		var asked = 0
		XCTAssertEqual(failure { _ = try run(path, admission: { _, _ in
			asked += 1
			if asked == 2 { throw OwnedRuntimeInstallFailure.signature }
		}) }, .signature)
		XCTAssertEqual(openFileCount(), files)
	}

	func testAFolderSwappedAfterTheFirstLookStartsNothing() throws {
		let mark = folder.appendingPathComponent("ran").path
		let path = try program(":")
		var asked = 0
		XCTAssertNotNil(failure { _ = try run(path, admission: { _, _ in
			asked += 1
			guard asked == 1 else { return }
			try FileManager.default.moveItem(at: self.tools, to: self.folder.appendingPathComponent("former"))
			try FileManager.default.createDirectory(at: self.tools, withIntermediateDirectories: false)
			_ = try self.program("echo ran > '\(mark)'")
		}) })
		XCTAssertFalse(FileManager.default.fileExists(atPath: mark))
	}

	func testOnlyTheProgramsFolderIsLookedAtNotWhatLiesBesideIt() throws {
		let path = try program(":")
		XCTAssertEqual(mkfifo(tools.appendingPathComponent("pipe").path, 0o600), 0)
		XCTAssertEqual(try run(path).status, 0)
	}

	/// The child is collected by the system as soon as it ends: its end is unknown, which is never an answer.
	private func endUnknown(_ script: String, timeout: TimeInterval) throws -> OwnedRuntimeInstallFailure? {
		let path = try program(script)
		var asked = 0
		let former = signal(SIGCHLD, SIG_DFL)
		defer { signal(SIGCHLD, former) }
		return failure { _ = try run(path, timeout: timeout, admission: { _, _ in
			asked += 1
			if asked == 2 { signal(SIGCHLD, SIG_IGN) }
		}) }
	}

	func testAChildCollectedElsewhereIsAnErrorAtOnce() throws {
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(try endUnknown("echo done", timeout: 8), .cleanupPending)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 6)
	}

	func testAKilledChildWhoseEndCannotBeReadIsAnError() throws {
		XCTAssertEqual(try endUnknown("trap '' TERM; exec sleep 30", timeout: 0.3), .cleanupPending)
	}

	func testAnOutputStillHeldAfterTheEndIsNotAnAnswer() throws {
		// The background sleep is the script's own child: it keeps the output open and ends by itself.
		let path = try program("sleep 2 & echo begun; exit 0")
		XCTAssertEqual(failure { _ = try run(path) }, .source)
	}

	func testALateAnswerWithinTheTimeIsRead() throws {
		let observed = try run(program("sleep 0.3; echo done"))
		XCTAssertFalse(observed.timedOut)
		XCTAssertEqual(String(decoding: observed.bytes, as: UTF8.self), "done\n")
	}

	func testATimedOutProgramIsAskedToEndBeforeItIsKilled() throws {
		let asked = try run(program("trap 'exit 7' TERM; while :; do sleep 0.05; done"), timeout: 0.4)
		XCTAssertTrue(asked.timedOut)
		XCTAssertEqual(asked.status, 7, "it ended on the request, with its own status")
		// It is given a short while, not a second: one that takes longer is killed.
		let slow = try run(program("trap 'sleep 0.7; exit 7' TERM; while :; do sleep 0.05; done"), timeout: 0.4)
		XCTAssertTrue(slow.timedOut)
		XCTAssertEqual(slow.status, 0)
	}
#endif
}
