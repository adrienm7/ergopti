// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramPatienceTests.swift

// ==============================================================================
// MODULE: Owned Program Patience Tests
// DESCRIPTION:
// The guardian and the bridge of a private program while nothing happens: they
// sleep instead of asking again. And what the bridge says when nobody reads it
// yet, or when it can open nothing more.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramPatienceTests: XCTestCase {
	private var folder: URL!
	private let idle: TimeInterval = 0.8
	/// A quarter of the wait: starting the role costs less, a loop without a pause costs nearly all of it.
	private var allowed: TimeInterval { idle / 4 }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("patience " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("config".utf8).write(to: folder.appendingPathComponent("config"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func request(_ script: String) throws -> String {
		let hash = SHA256.hash(data: Data("config".utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", script, folder.path],
			"source_path": path("config"), "source_sha256": hash]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	private func script(_ body: String) throws -> String {
		let program = path("guardian")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + body + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		return program
	}
	private func wait(_ time: TimeInterval) {
		let end = ProcessInfo.processInfo.systemUptime + time
		while ProcessInfo.processInfo.systemUptime < end { usleep(LauncherTimings.testPoll.microseconds) }
	}

	// MARK: - The guardian

	func testAGuardianWithoutARequestSleeps() throws {
		let used = try ProcessorTime.ofChildren {
			let guardian = try LauncherRoleProcess(["--owned-program-guardian"], socket: true)
			self.wait(self.idle)
			guardian.hangUp()
			XCTAssertEqual(guardian.exit(), 0)
			guardian.end()
		}
		XCTAssertLessThan(used, allowed)
	}

	func testAGuardianSleepsWhileItsProgramIsHeldAndWhileItRuns() throws {
		for running in [false, true] {
			let used = try ProcessorTime.ofChildren {
				let guardian = try LauncherRoleProcess(["--owned-program-guardian"], socket: true)
				guardian.say(try self.request("sleep 60"))
				XCTAssertEqual(guardian.next(), "V1 HELD")
				if running {
					guardian.say("ACTIVATE\n")
					XCTAssertEqual(guardian.next(), "V1 ACTIVE")
				}
				self.wait(self.idle)
				guardian.hangUp()
				XCTAssertEqual(guardian.exit(), 0)
				guardian.end()
			}
			XCTAssertLessThan(used, allowed, "\(running)")
		}
	}

	// MARK: - The bridge

	func testABridgeSleepsUntilItsGuardianSpeaks() throws {
		let program = try script("read -r request <&3; sleep \(idle); printf 'V1 REFUSED 1\\n' >&3")
		for leaves in [false, true] {
			let words = try request("exit 0")
			let used = ProcessorTime.ofThisThread {
				let result = inProcessRole(words, hangsUp: leaves) { OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096) }
				XCTAssertEqual(result.said, ["V1 REFUSED 1"])
				XCTAssertEqual(result.exit, 0)
			}
			XCTAssertLessThan(used, allowed, "\(leaves)")
		}
	}

	func testARefusalWaitsForItsReaderAndIsSaidOnce() throws {
		let absent = path("absent")
		let result = try InterruptedCall.whileOutputIsFull { OwnedProgramWorker.runBridge(executable: absent, maximumRequestBytes: 4096) }
		XCTAssertEqual(result.status, 0)
		XCTAssertEqual(String(decoding: result.said, as: UTF8.self), "V1 REFUSED \(ESTALE)\n")
	}

	func testABridgeThatCanOpenNothingMoreSaysWhy() throws {
		let program = try script("echo ran > ran")
		let result = DescriptorLimit.during { leave in
			inProcessRole {
				var system = StoppedGuardianSystem()
				system.identity = { let found = LeaseExecutableIdentity.capture(at: $0); leave(0); return found }
				return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096, system)
			}
		}
		XCTAssertEqual(result.said, ["V1 REFUSED \(EMFILE)"])
		XCTAssertEqual(result.exit, 0)
		XCTAssertFalse(FileManager.default.fileExists(atPath: path("ran")))
	}

	/// A folder in the place of the standard input answers every read with an error.
	func testAnInputThatCannotBeReadIsAHangUp() throws {
		let program = try script("cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3")
		let place = Darwin.open(folder.path, O_RDONLY | O_CLOEXEC)
		let result = inProcessRole {
			HeldDescriptor.replace(STDIN_FILENO, by: place)
			return OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: 4096)
		}
		XCTAssertEqual(result.said, ["V1 REFUSED 1"])
		XCTAssertEqual(result.exit, 0)
	}

	// MARK: - The configuration

	func testAFileCutWhileItIsReadIsRefusedAtOnce() throws {
		let source = path("long"), bytes = Data(repeating: 7, count: 10_000)
		try bytes.write(to: URL(fileURLWithPath: source))
		let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
		var asked = 0
		XCTAssertFalse(ownedProgramSourceAdmitted(OwnedProgramRequest(executable: "/bin/sh", arguments: [], sourcePath: source, sourceSHA256: digest)) {
			asked += 1
			if asked == 1 { XCTAssertEqual(truncate(source, 0), 0) }
			errno = EINTR
			return asked > 50
		})
		XCTAssertEqual(asked, 1, "the end of the file is not an interruption")
	}
}
