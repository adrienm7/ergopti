// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramLimitTests.swift

// ==============================================================================
// MODULE: Owned Program Limit Tests
// DESCRIPTION:
// The limits between the driver and the program it starts: a request longer than
// a program can receive is dropped whole, one of exactly that length passes, and
// a driver that vanishes without a word takes its program with it.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramLimitTests: XCTestCase {
	private var folder: URL!
	private let limit = 4096

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("limits " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("config".utf8).write(to: folder.appendingPathComponent("config"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func request(_ script: String) throws -> String {
		let hash = SHA256.hash(data: Data("config".utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", script, folder.path], "source_path": path("config"), "source_sha256": hash]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	/// A request whose line has this many bytes, its end included.
	private func request(bytes: Int) throws -> String {
		let short = try request("")
		return try request(String(repeating: "x", count: bytes - short.utf8.count))
	}
	/// The bridge, limited to 4096 bytes, before a guardian that writes down all it hears.
	private func bridge(_ words: String) throws -> (said: [String], exit: Int32, heard: String?) {
		let program = path("guardian")
		try "#!/bin/sh\ncat <&3 > \"$(dirname \"$0\")/heard\"; echo 'V1 REFUSED 1' >&3\n".write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		let result = inProcessRole(words, hangsUp: true) { OwnedProgramWorker.runBridge(executable: program, maximumRequestBytes: limit) }
		return (result.said, result.exit, text("heard"))
	}

	func testARequestOfTheWholeLimitPasses() throws {
		let whole = try request(bytes: limit)
		XCTAssertEqual(whole.utf8.count, limit)
		let result = try bridge(whole)
		XCTAssertEqual(result.heard, whole)
		XCTAssertEqual(result.said, ["V1 REFUSED 1"])
		XCTAssertEqual(result.exit, 0)
	}

	/// Nothing of it is passed: a program started with half its arguments would do something else.
	func testATextOverTheLimitIsDroppedWhole() throws {
		for words in [try request(bytes: limit + 1), String(repeating: "x", count: limit + 1), String(repeating: "x", count: 3 * limit)] {
			let result = try bridge(words)
			XCTAssertEqual(result.heard, "", "\(words.utf8.count)")
			XCTAssertEqual(result.said, ["V1 REFUSED 1"])
			XCTAssertEqual(result.exit, 0)
		}
	}

	/// Both ways are closed at once, so the guardian has nobody to tell; it still ends what it started.
	func testADriverThatVanishesTakesItsProgramWithIt() throws {
		for running in [false, true] {
			let guardian = try LauncherRoleProcess(["--owned-program-guardian"], socket: true)
			guardian.say(try request("echo $$ > \"$0/ran\"; exec sleep 60"))
			XCTAssertEqual(guardian.next(), "V1 HELD")
			if running {
				guardian.say("ACTIVATE\n")
				XCTAssertEqual(guardian.next(), "V1 ACTIVE")
				LeaseGuardianFixture.until("it runs") { text("ran")?.hasSuffix("\n") == true }
			}
			guardian.vanish()
			XCTAssertEqual(guardian.exit(), 0, "\(running)")
			if running {
				let program = try XCTUnwrap(text("ran").flatMap { pid_t($0.trimmingCharacters(in: .newlines)) })
				XCTAssertEqual(kill(program, 0), -1, "the program is gone")
			} else { XCTAssertNil(text("ran")) }
			guardian.end()
		}
	}
}
