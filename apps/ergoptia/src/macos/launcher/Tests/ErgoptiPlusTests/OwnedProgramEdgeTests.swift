// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramEdgeTests.swift

// ==============================================================================
// MODULE: Owned Program Edge Tests
// DESCRIPTION:
// What the two processes of a user's program do at their edges: an activation
// sent too early, a driver that reads or listens badly, inherited signal
// settings and a closed standard input.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramEdgeTests: XCTestCase {
	private var folder: URL!
	private var formerPipe: (@convention(c) (Int32) -> Void)?

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("program edges " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("config".utf8).write(to: folder.appendingPathComponent("config"))
		formerPipe = signal(SIGPIPE, SIG_IGN)
	}
	override func tearDownWithError() throws {
		signal(SIGPIPE, formerPipe)
		try FileManager.default.removeItem(at: folder)
	}

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
	private func request(_ script: String) throws -> String {
		let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", script, folder.path],
			"source_path": path("config"), "source_sha256": digest(Data("config".utf8))]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	private func guardian() throws -> LauncherRoleProcess { try LauncherRoleProcess(["--owned-program-guardian"], socket: true) }

	/// A shell script that stands where the guardian should be.
	private func script(_ body: String) throws -> String {
		let program = path("guardian")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return program
	}

	// MARK: - The guardian

	func testAnActivationSentBeforeTheProgramIsHeldRunsNothing() throws {
		let guardian = try guardian()
		guardian.say(try request("echo ran >> \"$0/ran\"") + "ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["V1 REFUSED \(ECANCELED)"])
		XCTAssertNil(text("ran"))
		guardian.end()
	}

	func testAnInheritedIgnoredChildSignalDoesNotLoseTheProgramsEnd() throws {
		let former = signal(SIGCHLD, SIG_IGN)
		let started = Result { try guardian() }
		signal(SIGCHLD, former)
		let role = try started.get()
		role.say(try request("exit 7"))
		XCTAssertEqual(role.next(), "V1 HELD")
		role.say("ACTIVATE\n")
		XCTAssertEqual(role.rest(), ["V1 ACTIVE", "V1 RETIRED 7"])
		XCTAssertEqual(role.exit(), 0)
		role.end()
	}

	// MARK: - The bridge

	func testAnInheritedIgnoredChildSignalDoesNotFailTheBridge() throws {
		let program = try script("read -r request <&3; printf 'V1 REFUSED 22\\n' >&3")
		let former = signal(SIGCHLD, SIG_IGN)
		let started = Result { try LauncherRoleProcess(["--owned-program-worker"], named: program) }
		signal(SIGCHLD, former)
		let bridge = try started.get()
		bridge.say(try request("exit 0"))
		XCTAssertEqual(bridge.rest(), ["V1 REFUSED 22"])
		XCTAssertEqual(bridge.exit(), 0)
		bridge.end()
	}

	/// Each of these leaves the guardian waiting for the bridge to close its side.
	func testAGuardianThatBreaksTheRulesIsLetGoAtOnce() throws {
		for words in ["printf '%0129d' 0 >&3", "printf 'V1 GONE\\n' >&3"] {
			let program = try script("\(words); cat <&3 > /dev/null")
			let bridge = try LauncherRoleProcess(["--owned-program-worker"], named: program)
			XCTAssertEqual(bridge.rest(), [], words)
			XCTAssertEqual(bridge.exit(), 70, words)
			bridge.end()
		}
	}

	func testAReceiptNobodyHearsEndsTheGuardianAndFails() throws {
		let program = try script("read -r request <&3; printf 'V1 HELD\\n' >&3; cat <&3 > /dev/null")
		let bridge = try LauncherRoleProcess(["--owned-program-worker"], named: program)
		bridge.stopListening()
		bridge.say(try request("exit 0"))
		XCTAssertEqual(bridge.exit(), 70)
		bridge.end()
	}

	func testARefusalNobodyHearsIsAFailure() throws {
		let bridge = try LauncherRoleProcess(["--owned-program-worker"], named: path("absent"))
		bridge.stopListening()
		XCTAssertEqual(bridge.exit(), 74)
		bridge.end()
	}

	/// Runs the bridge in this process: a thread writes the driver's words, a file takes what it says.
	private func bridge(_ words: String, limit: Int, program: String) throws -> (said: String, exit: Int32) {
		var feed: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&feed), 0)
		XCTAssertEqual(fcntl(feed[1], F_SETFD, FD_CLOEXEC), 0)
		fflush(nil)
		let input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10), output = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 10)
		let said = Darwin.open(path("said"), O_WRONLY | O_CREAT | O_TRUNC, 0o600)
		dup2(feed[0], STDIN_FILENO)
		dup2(said, STDOUT_FILENO)
		Darwin.close(feed[0])
		Darwin.close(said)
		let written = DispatchSemaphore(value: 0), target = feed[1], data = Data(words.utf8)
		Thread.detachNewThread {
			var offset = 0
			while offset < data.count {
				let count = data.withUnsafeBytes { Darwin.write(target, $0.baseAddress!.advanced(by: offset), data.count - offset) }
				if count <= 0 { break }
				offset += count
			}
			Darwin.close(target)
			written.signal()
		}
		let status = OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: limit)
		dup2(input, STDIN_FILENO)
		dup2(output, STDOUT_FILENO)
		Darwin.close(input)
		Darwin.close(output)
		XCTAssertEqual(written.wait(timeout: .now() + 30), .success)
		return (text("said") ?? "", status)
	}

	/// The guardian is late to read, so the request goes over in pieces.
	func testALongRequestReachesALateGuardianByteForByte() throws {
		let program = try script("sleep 0.3; cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
		let words = try request("exit 0; " + String(repeating: "abcdefgh", count: 100_000))
		let result = try bridge(words, limit: 1_000_000, program: program)
		XCTAssertEqual(result.said, "V1 REFUSED 1\n")
		XCTAssertEqual(result.exit, 0)
		XCTAssertTrue(text("heard") == words, "\(text("heard")?.utf8.count ?? -1) of \(words.utf8.count)")
	}

	func testOrdersAGuardianDoesNotReadArePiledUpToTheLimitOnly() throws {
		let program = try script("sleep 0.5; cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
		let first = try request("exit 0")
		let words = first + String(repeating: "ACTIVATE\n", count: 200_000)
		// Twice what one read brings, so that only the orders not yet passed on reach the limit.
		let result = try bridge(words, limit: 8192, program: program)
		XCTAssertEqual(result.said, "V1 REFUSED 1\n")
		let heard = try XCTUnwrap(text("heard"))
		XCTAssertTrue(heard.hasPrefix(first))
		XCTAssertLessThan(heard.utf8.count, words.utf8.count)
	}

	func testAClosedStandardInputKeepsTheGuardianFromEverRunning() throws {
		let program = try script("echo ran > ran")
		fflush(nil)
		let input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10), output = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 10)
		let said = Darwin.open(path("said"), O_WRONLY | O_CREAT | O_TRUNC, 0o600)
		dup2(said, STDOUT_FILENO)
		Darwin.close(said)
		Darwin.close(STDIN_FILENO)
		let status = OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096)
		dup2(input, STDIN_FILENO)
		dup2(output, STDOUT_FILENO)
		Darwin.close(input)
		Darwin.close(output)
		XCTAssertEqual(status, 0)
		XCTAssertEqual(text("said"), "V1 REFUSED \(EBADF)\n")
		XCTAssertNil(text("ran"))
	}

	func testAGuardianThatCannotBeResumedIsAskedAgainAfterAPause() throws {
		let program = try script("exit 0")
		var pauses: [useconds_t] = [], looks = 0
		var system = StoppedGuardianSystem()
		system.signal = { child, number in
			if number == SIGCONT { errno = EPERM; return -1 }
			return Darwin.kill(child, number)
		}
		system.wait = { child in
			looks += 1
			if looks == 1 { return 0 }
			var status: Int32 = 0
			return waitpid(child, &status, 0)
		}
		system.pause = { pauses.append($0); return true }
		let result = inProcessRole { OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096, system) }
		XCTAssertEqual(result.said, ["V1 REFUSED \(EPERM)"])
		XCTAssertEqual(pauses.count, 1)
		XCTAssertGreaterThan(pauses.first ?? 0, 0, "a look again is never a busy loop")
	}

	// MARK: - The configuration fence

	private func admitted(_ source: String, _ digest: String, interrupted: () -> Bool = { false }) -> Bool {
		ownedProgramSourceAdmitted(OwnedProgramRequest(executable: "/bin/sh", arguments: [], sourcePath: source,
			sourceSHA256: digest), interrupted: interrupted)
	}

	func testALinkPointedElsewhereWhileItIsReadIsRefused() throws {
		let bytes = Data(repeating: 7, count: 10_000), link = path("link")
		try bytes.write(to: folder.appendingPathComponent("first"))
		try bytes.write(to: folder.appendingPathComponent("second"))
		XCTAssertEqual(symlink(path("first"), link), 0)
		var asked = 0
		XCTAssertFalse(admitted(link, digest(bytes), interrupted: {
			asked += 1
			if asked == 2 { XCTAssertEqual(unlink(link), 0); XCTAssertEqual(symlink(path("second"), link), 0) }
			return false
		}))
	}

	/// A successful read leaves the error number of an earlier call in place.
	func testAStaleErrorNumberDoesNotRepeatARead() {
		var asked = 0
		XCTAssertTrue(admitted(path("config"), digest(Data("config".utf8)), interrupted: {
			asked += 1
			errno = EINTR
			return asked > 50
		}))
	}

	/// A service started without a standard input gets 0 for the first file it opens.
	func testAConfigurationOpenedAsDescriptorZeroIsStillRead() {
		let saved = dup(STDIN_FILENO)
		Darwin.close(STDIN_FILENO)
		let read = admitted(path("config"), digest(Data("config".utf8)))
		if saved >= 0 {
			dup2(saved, STDIN_FILENO)
			Darwin.close(saved)
		}
		XCTAssertTrue(read)
	}
}
