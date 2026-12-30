// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/SuspendedImageRelayCustodyTests.swift

// ==============================================================================
// MODULE: Suspended Image Relay Custody Tests
// DESCRIPTION:
// The sign-in relay at the edges of its life: a descriptor somebody else closed,
// an interrupted look at its end, and a line one byte too long.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class SuspendedImageRelayCustodyTests: XCTestCase {
	private typealias Relay = SuspendedImageProxyRelay
	private var folder: URL!
	private var program: String { folder.appendingPathComponent(Relay.executableName).path }
	private let token = String(repeating: "9f", count: 32)
	private var line: String { "{\"schema\":1,\"port\":4321,\"token\":\"\(token)\"}" }
	private var route: Relay.Outcome { .route(port: 4321, token: token) }

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func pause() { usleep(LauncherTimings.testPoll.microseconds) }
	private func start(_ relay: Relay, _ script: String, errors: Int32 = -1) throws -> Relay.Outcome {
		try Data("#!/bin/sh\n\(script)\n".utf8).write(to: URL(fileURLWithPath: program))
		XCTAssertEqual(chmod(program, 0o755), 0)
		let deadline = Date(timeIntervalSinceNow: 20)
		let request = ManagedProxyRelayRequest(upstream: "http://proxy:8080", dialMilliseconds: 11, handshakeMilliseconds: 22,
			idleMilliseconds: 33, environment: [:])
		return relay.start(path: program, request: request, home: "/", errorDescriptor: errors, remaining: { Date() < deadline },
			pause: pause, admission: { _ in true })
	}
	/// The pipes this process holds: other parts of it may open something else meanwhile.
	private func held() -> Set<Int32> {
		Set((0..<min(getdtablesize(), 4096)).filter {
			var value = stat()
			return fstat($0, &value) == 0 && value.st_mode & S_IFMT == S_IFIFO
		})
	}
	/// Whether this process may write through `number`.
	private func writes(_ number: Int32) -> Bool { fcntl(number, F_GETFL) & O_ACCMODE == O_WRONLY }

	/// One byte over the longest line is refused at once: no end of line could make it shorter.
	func testALineOneByteTooLongIsNotWaitedFor() throws {
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertEqual(try start(Relay(), "printf '%0257d' 0; cat"), .refused("relay_unavailable"))
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 5)
	}

	/// The longest line is looked at as it came, whatever follows it.
	func testALineOfTheLongestSizeIsTheRoute() throws {
		let relay = Relay(), padded = "{" + String(repeating: " ", count: 255 - line.utf8.count) + line.dropFirst()
		XCTAssertEqual(try start(relay, "printf '%s\\nx' '\(padded)'; cat"), route)
		XCTAssertEqual(relay.stop(pause: pause), 0)
	}

	/// The largest number of JSON has no place among the signed ones.
	func testANumberAboveTheSignedOnesIsRefused() {
		XCTAssertNil(ManagedProxyRelayRequest.integer(NSNumber(value: UInt64.max)))
		XCTAssertEqual(ManagedProxyRelayRequest.integer(NSNumber(value: Int64.max)), Int64.max)
	}

	/// Zero is a descriptor like the others, not the absence of one.
	func testItsComplaintsMayGoToTheFirstDescriptor() throws {
		let relay = Relay()
		XCTAssertEqual(try start(relay, "echo '\(line)'; cat", errors: 0), route)
		XCTAssertEqual(relay.stop(pause: pause), 0)
	}

	func testARelayAlreadyGoneCostsNoWait() throws {
		let relay = Relay()
		XCTAssertEqual(try start(relay, "echo '\(line)'"), route)
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		var waits = 0
		XCTAssertEqual(relay.stop(pause: { waits += 1; self.pause() }), 0)
		XCTAssertEqual(waits, 0)
	}

	/// The error number an owner's wait leaves behind says nothing about the relay.
	func testAStaleErrorNumberDoesNotHoldTheLookAtItsEnd() throws {
		let relay = Relay()
		XCTAssertEqual(try start(relay, "echo '\(line)'; sleep 1; exit 0"), route)
		var waits = 0
		errno = EINTR
		XCTAssertEqual(relay.stop(pause: { waits += 1; self.pause(); errno = EINTR }), 0)
		XCTAssertGreaterThan(waits, 3, "its owner drains the log at each wait")
	}

	/// A pipe closed by somebody else is told with the system's reason, whichever it is.
	func testAPipeThatIsNoLongerItsOwnFailsTheStop() throws {
		for closed in ["input", "output"] {
			let before = held(), relay = Relay()
			XCTAssertEqual(try start(relay, "echo '\(line)'; cat"), route)
			let mine = held().subtracting(before)
			XCTAssertEqual(mine.count, 2)
			let number = try XCTUnwrap(mine.first { writes($0) == (closed == "input") })
			Darwin.close(number)
			XCTAssertEqual(relay.stop(pause: pause), EBADF, closed)
			XCTAssertTrue(held().isDisjoint(with: mine), closed)
		}
	}

	/// The first failure is the one that is told, though the relay then had to be killed.
	func testTheFirstFailureOfAStopIsKept() throws {
		let before = held(), relay = Relay()
		XCTAssertEqual(try start(relay, "echo '\(line)'; exec sleep 30"), route)
		let number = try XCTUnwrap(held().subtracting(before).first(where: writes))
		Darwin.close(number)
		XCTAssertEqual(relay.stop(pause: pause), EBADF)
	}

	/// Any of the three rights to run it is enough, the owner's or not.
	func testAProgramOnlyOthersMayRunIsStillAProgram() throws {
		try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: program))
		for mode: mode_t in [0o601, 0o610, 0o700] {
			XCTAssertEqual(chmod(program, mode), 0)
			XCTAssertTrue(Relay.admitted(program, signed: { _ in true }), String(mode, radix: 8))
		}
	}
}
