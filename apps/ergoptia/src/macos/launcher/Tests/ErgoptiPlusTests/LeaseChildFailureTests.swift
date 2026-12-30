// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseChildFailureTests.swift

// ==============================================================================
// MODULE: Lease Child Failure Tests
// DESCRIPTION:
// The children of a keyboard session when something is short or goes wrong: too
// few descriptors, a program that is absent, a child the system already took, a
// child to be ended. Each is named for what it is, asked to leave before it is
// killed, and no descriptor is left behind or handed down.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseChildFailureTests: XCTestCase {
	private let token = "0123456789abcdef0123456789abcdef"
	private var folder: URL!

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("a child " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private var identity: LeaseIdentity {
		LeaseIdentity(cliPath: "/a tool", token: token, modeName: "ergopti_mode_" + token, revokedName: "ergopti_revoked_" + token, initialMode: 1, heartbeatSeconds: 2.5)
	}
	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func program(_ script: String) throws -> String {
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + script + "\n").write(toFile: path("program"), atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(path("program"), 0o755), 0)
		return path("program")
	}
	private func execute(_ program: String, timeout: TimeInterval = 20, closing: [Int32] = []) -> LeaseCLIResult {
		PosixLeaseCLIExecutor().execute(cliPath: program, payload: "{}", timeout: timeout, interruption: { .none }, closingDescriptors: closing)
	}
	/// Leaves this process room for exactly `room` more descriptors while the body runs.
	private func withRoom(for room: Int, _ body: () -> Void) {
		var limit = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &limit), 0)
		var lowered = limit
		lowered.rlim_cur = 256
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &lowered), 0)
		var fillers: [Int32] = []
		while true {
			let filler = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)
			guard filler >= 0 else { break }
			fillers.append(filler)
		}
		for _ in 0..<room { Darwin.close(fillers.removeLast()) }
		body()
		fillers.forEach { Darwin.close($0) }
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limit), 0)
	}

	func testTheSocketOfASessionNeedsRoomAndLeavesNoneBehind() {
		let files = steadyOpenFileCount()
		for room in [0, 1, 2, 3] {
			var made = false, left = 0
			withRoom(for: room) {
				let before = openFileCount()
				let ends = makeReservedLeaseSocketEndpoints()
				made = ends != nil
				left = openFileCount() - before
				if let ends { Darwin.close(ends.outerDescriptor); Darwin.close(ends.innerDescriptor) }
			}
			XCTAssertFalse(made, "room for \(room)")
			XCTAssertEqual(left, 0, "room for \(room)")
		}
		XCTAssertEqual(openFileCount(), files)
	}

	func testAToolWithoutRoomForItsPipeIsNamedSo() throws {
		let tool = try program("exit 0"), files = steadyOpenFileCount()
		for room in [0, 1, 2] {
			var result = LeaseCLIResult.success
			withRoom(for: room) { result = execute(tool) }
			XCTAssertEqual(result, .spawnFailed(EMFILE), "room for \(room)")
		}
		XCTAssertEqual(openFileCount(), files)
	}

	func testAnAbsentToolLeavesNoDescriptor() {
		let files = steadyOpenFileCount()
		XCTAssertEqual(execute(path("absent")), .spawnFailed(ENOENT))
		XCTAssertEqual(openFileCount(), files)
	}

	func testARunKeepsThisProcessItsOutput() throws {
		let copy = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 100)
		defer { Darwin.close(copy) }
		let result = execute(try program("exit 0"))
		let kept = fcntl(STDOUT_FILENO, F_GETFD) != -1
		if !kept { _ = dup2(copy, STDOUT_FILENO) }
		XCTAssertEqual(result, .success)
		XCTAssertTrue(kept)
	}

	func testTheErrorOutputIsNeverClosedForTheTool() throws {
		XCTAssertEqual(execute(try program("echo word >&2"), closing: [STDERR_FILENO]), .diagnosticOutput)
	}

	/// A child the system collects by itself has no end to read: that is no success.
	func testAChildAlreadyTakenIsAFailure() throws {
		let tool = try program("exit 0")
		let previous = Darwin.signal(SIGCHLD, SIG_IGN)
		defer { _ = Darwin.signal(SIGCHLD, previous) }
		XCTAssertEqual(execute(tool), .failed(ECHILD))
		let inner = try XCTUnwrap(PosixLeaseInnerSpawner(executablePath: tool).spawn(identity: identity))
		inner.reapBlocking()
		XCTAssertTrue(inner.reaped)
		inner.closeSocket()
	}

	func testAToolThatTakesTooLongIsAskedToLeaveFirst() throws {
		let tool = try program("trap ': > asked; kill $!; exit 0' TERM; sleep 60 > /dev/null 2>&1 & wait")
		XCTAssertEqual(execute(tool, timeout: 0.5), .timedOut)
		XCTAssertTrue(FileManager.default.fileExists(atPath: path("asked")))
	}

	func testTheGroupOfASessionIsAskedToLeaveFirst() throws {
		let script = try program("trap ': > asked; exit 0' TERM; sleep 60 & echo 'READY 1' >&3; wait")
		let inner = try XCTUnwrap(PosixLeaseInnerSpawner(executablePath: script).spawn(identity: identity))
		defer { inner.closeSocket() }
		let deadline = Date(timeIntervalSinceNow: 20)
		var ready = false
		while !ready && Date() < deadline {
			if case .lines(let lines) = inner.readLines() { ready = lines == ["READY 1"] }
		}
		XCTAssertTrue(ready)
		inner.reapAfterFenceOrTerminate()
		XCTAssertTrue(FileManager.default.fileExists(atPath: path("asked")))
	}

	/// The empty stream opened for the child's own three must not stay open under another number.
	/// The shell keeps nothing of its own under that number while it looks: no redirection is in force.
	func testTheInnerIsHandedNoSpareStream() throws {
		var held: [Int32] = [Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC)]
		defer { held.forEach { Darwin.close($0) } }
		while (held.last ?? 0) <= kInnerControlDescriptor { held.append(fcntl(held[0], F_DUPFD_CLOEXEC, 0)) }
		let spare = fcntl(held[0], F_DUPFD_CLOEXEC, 0)
		Darwin.close(spare)
		let script = try program("if [ /dev/fd/\(spare) -ef /dev/null ]; then found=open; else found=closed; fi; echo $found > seen")
		let inner = try XCTUnwrap(PosixLeaseInnerSpawner(executablePath: script).spawn(identity: identity))
		inner.reapBlocking()
		inner.closeSocket()
		XCTAssertEqual(try String(contentsOfFile: path("seen"), encoding: .utf8), "closed\n", "descriptor \(spare)")
	}
}
