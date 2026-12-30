// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseInnerSpawnTests.swift

// ==============================================================================
// MODULE: Lease Inner Spawn Tests
// DESCRIPTION:
// The process that holds a keyboard session, with a script in the launcher's
// place: what it is given, that a launcher replaced meanwhile never runs, what
// is still read once it left, and that it ends with everything it started.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseInnerSpawnTests: XCTestCase {
	private var folder: URL!
	private let token = "0123456789abcdef0123456789abcdef"
	private var files = 0

	override func setUpWithError() throws {
		ignoreBrokenPipesAsARole()
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("an inner " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		files = steadyOpenFileCount()
	}
	override func tearDownWithError() throws {
		assertOpenFiles(comeBackTo: files, "every file is closed")
		var status: Int32 = 0
		XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, "every process is collected")
		try FileManager.default.removeItem(at: folder)
	}

	private var identity: LeaseIdentity {
		LeaseIdentity(cliPath: "/a tool", token: token, modeName: "ergopti_mode_" + token, revokedName: "ergopti_revoked_" + token, initialMode: 1, heartbeatSeconds: 2.5)
	}
	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func launcher(_ script: String) throws -> String {
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + script + "\n").write(toFile: path("launcher"), atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(path("launcher"), 0o755), 0)
		return path("launcher")
	}
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	/// Reads until a line, the end or a refusal.
	private func next(_ inner: SpawnedLeaseInner) -> String {
		let deadline = Date().addingTimeInterval(20)
		while Date() < deadline {
			switch inner.readLines() {
			case .lines(let lines) where !lines.isEmpty: return lines.joined(separator: ",")
			case .eof(let lines): return "eof " + lines.joined(separator: ",")
			case .invalid: return "invalid"
			default: continue
			}
		}
		return "nothing"
	}

	func testTheInnerGetsItsIdentityAndOneSocketAlone() throws {
		let source = Darwin.open("/dev/null", O_RDONLY)
		defer { Darwin.close(source) }
		let closed = fcntl(source, F_DUPFD, 40), kept = fcntl(source, F_DUPFD, 40)
		defer { Darwin.close(closed); Darwin.close(kept) }
		let program = try launcher("""
		printf '%s\\n' "$@" > arguments
		read line; echo "[$line]" > input; echo lost; echo lost >&2
		for descriptor in 0 1 2 3 \(closed) \(kept); do if [ -e /dev/fd/$descriptor ]; then echo "$descriptor open"; else echo "$descriptor closed"; fi; done > files
		read order <&3; echo "$order" > order; echo 'READY 1' >&3; read order <&3
		""")
		let seen = try XCTUnwrap(LeaseExecutableIdentity.capture(at: program))
		let inner = try XCTUnwrap(PosixLeaseInnerSpawner(executablePath: program).spawn(identity: identity, closingDescriptors: [closed, 0, 1, 2, 3]))
		XCTAssertEqual(inner.processGroupID, inner.processID)
		XCTAssertEqual(getpgid(inner.processID), inner.processID)
		XCTAssertGreaterThan(inner.descriptor, 3)
		XCTAssertTrue(inner.send(.activate(1)))
		XCTAssertEqual(next(inner), "READY 1")
		XCTAssertEqual(text("order"), "ACTIVATE 1\n")
		XCTAssertEqual(text("input"), "[]\n")
		XCTAssertEqual(text("files"), "0 open\n1 open\n2 open\n3 open\n\(closed) closed\n\(kept) open\n")
		XCTAssertEqual(text("arguments")?.split(separator: "\n").map(String.init), [kKarabinerLeaseInnerFlag, "/a tool", identity.modeName, identity.revokedName,
			"2.5", seen.device, seen.inode])
		inner.closeSocket()
		inner.closeSocket()
		XCTAssertEqual(inner.descriptor, -1)
		XCTAssertFalse(inner.send(.stop), "the socket is closed")
		XCTAssertEqual(next(inner), "eof ")
		inner.reapBlocking()
		XCTAssertTrue(inner.reaped)
		inner.reapBlocking()
		inner.terminateOwnedProcessGroupAndReap()
	}

	func testALauncherReplacedBeforehandIsNotStarted() throws {
		let program = try launcher("echo ran > mark")
		let real = try XCTUnwrap(LeaseExecutableIdentity.capture(at: program)), other = LeaseExecutableIdentity(device: real.device, inode: "1")
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: program, expectedExecutableIdentity: other).spawn(identity: identity))
		var answers: [LeaseExecutableIdentity?] = [real, other]
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: program, executableIdentityReader: { _ in answers.removeFirst() }).spawn(identity: identity), "since it was first seen")
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: path("absent")).spawn(identity: identity))
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: program, executableIdentityReader: { _ in nil }).spawn(identity: identity))
		XCTAssertNil(text("mark"))
	}

	/// The path was changed between the check and the start: the process exists, but ran nothing.
	func testALauncherReplacedAtTheLastMomentNeverRuns() throws {
		let program = try launcher("echo ran > mark"), other = LeaseExecutableIdentity(device: "1", inode: "1")
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: program, expectedExecutableIdentity: other, executableIdentityReader: { _ in other }).spawn(identity: identity))
		XCTAssertNil(text("mark"))
	}

	func testAProgramThatCannotStartOrPrepareLeavesNothing() throws {
		try Data("not a program".utf8).write(to: folder.appendingPathComponent("launcher"))
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: path("launcher")).spawn(identity: identity))
		XCTAssertNil(PosixLeaseInnerSpawner(executablePath: try launcher("echo ran > mark"), addCloseAction: { _, _ in EINVAL }).spawn(identity: identity))
		XCTAssertNil(text("mark"))
	}

	private func afterLeaving(_ script: String) throws -> [String]? {
		let inner = try XCTUnwrap(PosixLeaseInnerSpawner(executablePath: try launcher(script)).spawn(identity: identity))
		inner.reapBlocking()
		defer { inner.closeSocket() }
		return inner.readRemainingLinesAfterHangup()
	}

	func testItsLastWordsAreReadOnceItLeft() throws {
		XCTAssertEqual(try afterLeaving("printf 'FENCED\\nFAILED 3' >&3"), ["FENCED", "FAILED 3"])
		XCTAssertEqual(try afterLeaving("exit 0"), [])
		XCTAssertNil(try afterLeaving("printf '\\n' >&3"), "not a word")
		let most = "for i in $(seq 32); do echo $i >&3; done"
		XCTAssertEqual(try afterLeaving(most), (1...32).map(String.init))
		XCTAssertNil(try afterLeaving(most + "; echo 33 >&3"), "more than one batch")
		XCTAssertNil(try afterLeaving(most + "; printf 33 >&3"))
	}

	func testItEndsWithEverythingItStarted() throws {
		let inner = try XCTUnwrap(PosixLeaseInnerSpawner(executablePath: try launcher("""
		trap '' TERM
		(trap '' TERM; echo "$$" > started; while :; do sleep 0.05; done) &
		echo $! > child
		echo 'READY 1' >&3
		while :; do sleep 0.05; done
		""")).spawn(identity: identity))
		XCTAssertEqual(next(inner), "READY 1")
		let child = try XCTUnwrap(text("child").flatMap { pid_t($0.trimmingCharacters(in: .newlines)) })
		XCTAssertEqual(kill(child, 0), 0)
		let started = ProcessInfo.processInfo.systemUptime
		inner.reapAfterFenceOrTerminate()
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 10)
		XCTAssertTrue(inner.reaped)
		inner.closeSocket()
		// Its orphan is collected by the system a moment later.
		let deadline = Date().addingTimeInterval(10)
		while kill(child, 0) == 0, Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertEqual(kill(child, 0), -1)
	}

	func testTheTwoEndsOfASocketAreItsOwn() throws {
		let ends = try XCTUnwrap(makeReservedLeaseSocketEndpoints())
		defer { Darwin.close(ends.outerDescriptor); Darwin.close(ends.innerDescriptor) }
		assertOpenFiles(comeBackTo: files + 2, "its two files stay open")
		XCTAssertGreaterThan(ends.outerDescriptor, 3)
		XCTAssertGreaterThan(ends.innerDescriptor, 3)
		for (from, to) in [(ends.outerDescriptor, ends.innerDescriptor), (ends.innerDescriptor, ends.outerDescriptor)] {
			XCTAssertTrue(writeLeaseLine("STOP", to: from))
			var bytes = [UInt8](repeating: 0, count: 16)
			XCTAssertEqual(Darwin.read(to, &bytes, 16), 5)
			XCTAssertEqual(fcntl(from, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC)
		}
	}
}
