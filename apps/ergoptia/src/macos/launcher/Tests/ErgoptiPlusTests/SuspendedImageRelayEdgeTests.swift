// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageRelayEdgeTests.swift

// ==============================================================================
// MODULE: Suspended Image Relay Edge Tests
// DESCRIPTION:
// The sign-in relay at its edges: a line that arrives byte by byte or at its full
// length, a relay that goes away early or is killed, pipes that cannot be made,
// and the ends of them that no other program may keep.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageRelayEdgeTests: XCTestCase {
	private typealias Relay = SuspendedImageProxyRelay
	private var folder: URL!
	private var program: String { folder.appendingPathComponent(Relay.executableName).path }
	private let token = String(repeating: "9f", count: 32)
	private var line: String { "{\"schema\":1,\"port\":4321,\"token\":\"\(token)\"}" }
	private var route: Relay.Outcome { .route(port: 4321, token: token) }

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func pause() { usleep(LauncherTimings.testPoll.microseconds) }
	private func start(_ relay: Relay, _ script: String, errors: Int32 = -1, pause: (() -> Void)? = nil,
		admission: (() -> Void)? = nil) throws -> Relay.Outcome {
		try? FileManager.default.removeItem(atPath: program)
		try Data("#!/bin/sh\n\(script)\n".utf8).write(to: URL(fileURLWithPath: program))
		XCTAssertEqual(chmod(program, 0o755), 0)
		let deadline = Date(timeIntervalSinceNow: 20)
		let request = ManagedProxyRelayRequest(upstream: "http://proxy:8080", dialMilliseconds: 11, handshakeMilliseconds: 22,
			idleMilliseconds: 33, environment: [:])
		return relay.start(path: program, request: request, home: "/", errorDescriptor: errors, remaining: { Date() < deadline },
			pause: pause ?? { self.pause() }, admission: { _ in admission?(); return true })
	}
	/// A refusal that comes long before the admission would end.
	private func assertRefusedAtOnce(_ script: String, _ reason: String, line: UInt = #line) throws {
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(try start(Relay(), script), .refused(reason), script, line: line)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 3, script, line: line)
	}

	/// A refusal is over: the next relay is waited for and ended as if it were the first.
	func testARelayStartedAfterARefusalIsWaitedForAndEnded() throws {
		let relay = Relay()
		XCTAssertEqual(try start(relay, "exit 3"), .refused("relay_listen_failed"))
		XCTAssertEqual(try start(relay, "echo $$ > \"$0.pid\"; sleep 0.5; echo '\(line)'; cat"), route)
		XCTAssertEqual(relay.stop(pause: pause), 0)
		let number = try String(contentsOfFile: program + ".pid", encoding: .utf8).trimmingCharacters(in: .newlines)
		XCTAssertEqual(kill(try XCTUnwrap(pid_t(number)), 0), -1, "the second relay is still there")
	}

	func testALineBegunByOneByteIsReadWhole() throws {
		let relay = Relay(), rest = String(line.dropFirst())
		XCTAssertEqual(try start(relay, "printf '{'; sleep 0.3; printf '%s\\n' '\(rest)'; cat"), route)
		XCTAssertEqual(relay.stop(pause: pause), 0)
	}

	func testALineOfTheLongestLengthIsReadThoughItsEndComesLater() throws {
		let relay = Relay(), full = line + String(repeating: " ", count: 256 - line.utf8.count)
		XCTAssertEqual(try start(relay, "printf '%s' '\(full)'; sleep 0.3; echo; cat"), route)
		XCTAssertEqual(relay.stop(pause: pause), 0)
	}

	func testARelayThatLeavesIsRefusedAtOnce() throws {
		try assertRefusedAtOnce("exec >/dev/null; cat", "relay_unavailable")
		try assertRefusedAtOnce("sleep 5 & exit 3", "relay_listen_failed")
	}

	/// The wait between two looks is its owner's: it drains the engine's words meanwhile.
	func testItsOwnerIsGivenEachWait() throws {
		var waits = 0
		let relay = Relay()
		XCTAssertEqual(try start(relay, "sleep 0.3; echo '\(line)'; cat", pause: { waits += 1; self.pause() }), route)
		XCTAssertGreaterThan(waits, 0)
		XCTAssertEqual(relay.stop(pause: pause), 0)
	}

	/// The relay's ends are closed once: a file opened meanwhile keeps its descriptor.
	func testAFileOpenedWhileItIsAwaitedStaysOpen() throws {
		var opened: Int32 = -1
		let relay = Relay()
		XCTAssertEqual(try start(relay, "sleep 0.3; echo '\(line)'; cat", pause: {
			if opened < 0 { opened = open("/dev/null", O_RDONLY | O_CLOEXEC) }
			self.pause()
		}), route)
		XCTAssertNotEqual(fcntl(opened, F_GETFD), -1)
		Darwin.close(opened)
		XCTAssertEqual(relay.stop(pause: pause), 0)
	}

	func testARelayKilledAfterItsLineIsAFailure() throws {
		let relay = Relay()
		XCTAssertEqual(try start(relay, "echo '\(line)'; kill -9 $$"), route)
		XCTAssertEqual(relay.stop(pause: pause), EIO)
	}

	/// A program started meanwhile must not keep the relay's input open, or it never ends.
	func testNoOtherProgramKeepsItsPipes() throws {
		let relay = Relay()
		XCTAssertEqual(try start(relay, "echo '\(line)'; cat"), route)
		var child: pid_t = 0
		var argv: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sleep"), strdup("8"), nil]
		defer { argv.forEach { free($0) } }
		XCTAssertEqual(posix_spawn(&child, "/bin/sleep", nil, nil, &argv, nil), 0)
		XCTAssertEqual(relay.stop(pause: pause), 0)
		kill(child, SIGKILL)
		var status: Int32 = 0
		while waitpid(child, &status, 0) == -1 && errno == EINTR {}
	}

	/// Room for no pipe, one pipe, and both but nowhere for its complaints.
	func testNoRoomIsUnavailableAndLeavesNothingOpen() throws {
		for room in [0, 2, 4] {
			var former = rlimit(), fillers: [Int32] = []
			XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
			let files = openFileCount()
			let relay = Relay()
			let outcome = try start(relay, "echo '\(line)'", admission: {
				var small = former
				small.rlim_cur = 256
				XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &small), 0)
				while true {
					let descriptor = open("/dev/null", O_RDONLY | O_CLOEXEC)
					if descriptor < 0 { break }
					fillers.append(descriptor)
				}
				for _ in 0..<min(room, fillers.count) { Darwin.close(fillers.removeLast()) }
			})
			for descriptor in fillers { Darwin.close(descriptor) }
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			XCTAssertEqual(outcome, .refused("relay_unavailable"), "room \(room)")
			XCTAssertEqual(relay.stop(pause: pause), 0, "room \(room)")
			XCTAssertEqual(openFileCount(), files, "room \(room)")
		}
	}

	func testARequestWrittenAnotherWayIsRefused() {
		let good: [String: Any] = ["relay_upstream": "http://a:1", "relay_dial_ms": 2, "relay_handshake_ms": 2, "relay_idle_ms": 2]
		for key in ["relay_dial_ms", "relay_handshake_ms", "relay_idle_ms"] {
			XCTAssertNil(ManagedProxyRelayRequest.parse(good.merging([key: NSNumber(value: Double(2))]) { $1 }) ?? nil, key)
		}
		XCTAssertFalse(ManagedProxyRelayRequest.validUpstream("socks5:a:1"), "another scheme of the same length")
		XCTAssertFalse(ManagedProxyRelayRequest.validUpstream("http://a:000001"), "a port of six figures")
	}
}
