// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedProgramDialogueTests.swift

// ==============================================================================
// MODULE: Owned Program Dialogue Tests
// DESCRIPTION:
// The two processes that start a program for the user. The test talks to the
// guardian itself, then lets a script play a guardian that lies, repeats itself
// or leaves: the bridge must never report an end that was not proven.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedProgramDialogueTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("dialogue " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		try Data("config".utf8).write(to: folder.appendingPathComponent("config"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	/// A request to run this shell script.
	private func request(_ script: String, digest: String? = nil) throws -> String {
		let hash = SHA256.hash(data: Data("config".utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "executable": "/bin/sh", "arguments": ["-c", script, folder.path],
			"source_path": path("config"), "source_sha256": digest ?? hash]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	private func guardian() throws -> LauncherRoleProcess { try LauncherRoleProcess(["--owned-program-guardian"], socket: true) }

	// ===== The guardian =====

	func testAProgramIsHeldThenRunsOnceThenItsEndIsReported() throws {
		let guardian = try guardian()
		guardian.say(try request("echo ran >> \"$0/ran\"; exit 7"))
		XCTAssertEqual(guardian.next(), "V1 HELD")
		XCTAssertNil(text("ran"))
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest(), ["V1 ACTIVE", "V1 RETIRED 7"])
		XCTAssertEqual(text("ran"), "ran\n")
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
	}

	func testAnythingButOneActivationEndsTheHeldProgram() throws {
		for words in ["CANCEL\n", "ACTIVATE\nACTIVATE\n", "activate\n", "\n", "CANCEL\nACTIVATE\n", "STOP\nACTIVATE\n"] {
			let guardian = try guardian()
			guardian.say(try request("echo ran >> \"$0/ran\"; sleep 60"))
			XCTAssertEqual(guardian.next(), "V1 HELD", words)
			guardian.say(words)
			let rest = guardian.rest()
			XCTAssertEqual(rest.last, "V1 RETIRED \(128 + SIGKILL)", "\(words) \(rest)")
			XCTAssertFalse(rest.contains("V1 ACTIVE"), words)
			XCTAssertLessThanOrEqual(rest.filter { $0.hasPrefix("V1 PENDING") }.count, 1, words)
			XCTAssertEqual(guardian.exit(), 0, words)
			XCTAssertNil(text("ran"), words)
			guardian.end()
		}
	}

	func testAHangUpEndsAProgramThatRuns() throws {
		let guardian = try guardian()
		guardian.say(try request("echo $$ > \"$0/ran\"; sleep 60"))
		XCTAssertEqual(guardian.next(), "V1 HELD")
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.next(), "V1 ACTIVE")
		LeaseGuardianFixture.until("it runs") { text("ran")?.isEmpty == false }
		guardian.hangUp()
		XCTAssertEqual(guardian.rest().last?.hasPrefix("V1 RETIRED "), true, "its end is still told")
		XCTAssertEqual(guardian.exit(), 0)
		let program = try XCTUnwrap(text("ran").flatMap { pid_t($0.trimmingCharacters(in: .newlines)) })
		XCTAssertEqual(kill(program, 0), -1)
		guardian.end()
	}

	func testNothingStartsWithoutAnExactRequest() throws {
		let filled = try request("echo ran > \"$0/ran\"")
		let refusals: [(String, Int32)] = [("\n", EINVAL), ("{}\n", EINVAL), ("CANCEL\n", EINVAL), ("", ECANCELED), (String(filled.dropLast()), ECANCELED)]
		for (words, error) in refusals {
			let guardian = try guardian()
			if !words.isEmpty { guardian.say(words) }
			if error == ECANCELED { guardian.hangUp() }
			XCTAssertEqual(guardian.rest(), ["V1 REFUSED \(error)"], words)
			XCTAssertEqual(guardian.exit(), 0, words)
			guardian.end()
		}
		XCTAssertNil(text("ran"))
	}

	func testAConfigurationChangedSinceTheRequestRunsNothing() throws {
		let guardian = try guardian()
		guardian.say(try request("echo ran > \"$0/ran\"", digest: String(repeating: "0", count: 64)))
		XCTAssertEqual(guardian.next(), "V1 HELD")
		guardian.say("ACTIVATE\n")
		XCTAssertEqual(guardian.rest().last, "V1 RETIRED \(128 + SIGKILL)")
		XCTAssertNil(text("ran"))
		guardian.end()
	}

	// ===== The bridge, with a script in the guardian's place =====

	/// What the bridge says and how it exits when its guardian behaves like this script.
	private func bridge(_ script: String, _ words: String...) throws -> (said: [String], exit: Int32?) {
		let program = path("guardian")
		try ("#!/bin/sh\ncd \"$(dirname \"$0\")\"\n" + script + "\n").write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		let bridge = try LauncherRoleProcess(["--owned-program-worker"], named: program)
		defer { bridge.end() }
		for word in words { bridge.say(word) }
		return (bridge.rest(), bridge.exit())
	}

	func testTheBridgeRepeatsAGuardianThatEndsWell() throws {
		let (said, exit) = try bridge("""
		echo "$@" > arguments; read -r request <&3; printf '%s\\n' "$request" > request; echo 'V1 HELD' >&3; read order <&3; echo "$order" > order
		printf 'V1 ACTIVE\\nV1 PENDING 0\\nV1 RETIRED 3\\n' >&3
		""", try request("exit 3"), "ACTIVATE\n")
		XCTAssertEqual(said, ["V1 HELD", "V1 ACTIVE", "V1 PENDING 0", "V1 RETIRED 3"])
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(text("arguments"), "--owned-program-guardian\n")
		XCTAssertEqual(text("request"), try request("exit 3"))
		XCTAssertEqual(text("order"), "ACTIVATE\n")
	}

	func testAnEndThatIsNotProvenIsNeverASuccess() throws {
		let liars: [(String, [String], Int32)] = [
			("printf 'V1 REFUSED 22\\n' >&3", ["V1 REFUSED 22"], 0),
			("printf 'V1 HELD\\n' >&3", ["V1 HELD"], 70),
			("printf 'V1 HELD\\nV1 ACTIVE\\n' >&3", ["V1 HELD", "V1 ACTIVE"], 70),
			("exit 0", [], 70),
			("printf 'V1 RETIRED 0\\n' >&3; exit 3", ["V1 RETIRED 0"], 70),
			("printf 'V1 RETIRED 0\\n' >&3; kill -9 $$", ["V1 RETIRED 0"], 70),
			("printf 'V1 RETIRED 0' >&3", [], 70),
			("printf 'V1 RETIRED 0\\nV1' >&3", ["V1 RETIRED 0"], 70),
			("printf 'V1 HELD\\nV1 HELD\\nV1 RETIRED 0\\n' >&3", ["V1 HELD"], 70),
			("printf 'V1 PENDING 0\\nV1 PENDING 1\\nV1 RETIRED 0\\n' >&3", ["V1 PENDING 0"], 70),
			("printf 'V1 RETIRED 0\\nV1 RETIRED 1\\n' >&3", ["V1 RETIRED 0"], 70),
			("printf 'V1 GONE\\nV1 RETIRED 0\\n' >&3", [], 70),
			("printf '\\377\\nV1 RETIRED 0\\n' >&3", [], 70),
			("printf '%0129d' 0 >&3; sleep 5", [], 70),
		]
		for (script, lines, status) in liars {
			let (said, exit) = try bridge(script, try request("exit 0"))
			XCTAssertEqual(said, lines, script)
			XCTAssertEqual(exit, status, script)
		}
	}

	func testTheBridgePassesOnlyARequestThenItsTwoOrders() throws {
		let listen = "cat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3"
		let whole = try request("exit 0")
		// What came with the wrong word is dropped with it: the guardian only sees the end.
		for words in ["NOT A REQUEST\n", whole + "CANCEL\nSTOP\nCANCEL\n", whole + whole, whole + "ACTIVATE\nCANCEL\n\n"] {
			let (said, exit) = try bridge(listen, words)
			XCTAssertEqual(text("heard"), "", words)
			XCTAssertEqual(said, ["V1 REFUSED 1"])
			XCTAssertEqual(exit, 0)
		}
	}

	func testAWrongOrderEndsWhatWasAlreadyPassed() throws {
		let program = path("guardian")
		try """
		#!/bin/sh
		cd "$(dirname "$0")"
		read -r request <&3; echo 'V1 HELD' >&3; read -r order <&3; echo "$order" > order; echo 'V1 ACTIVE' >&3
		cat <&3 > heard; printf 'V1 RETIRED 9\\n' >&3

		""".write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		for word in ["STOP", "activate", "", try request("exit 0")] {
			let bridge = try LauncherRoleProcess(["--owned-program-worker"], named: program)
			bridge.say(try request("exit 0"))
			XCTAssertEqual(bridge.next(), "V1 HELD")
			bridge.say("CANCEL\n")
			XCTAssertEqual(bridge.next(), "V1 ACTIVE")
			XCTAssertEqual(text("order"), "CANCEL\n")
			bridge.say(word + "\n")
			XCTAssertEqual(bridge.rest(), ["V1 RETIRED 9"], word)
			XCTAssertEqual(text("heard"), "", word)
			XCTAssertEqual(bridge.exit(), 0)
			bridge.end()
		}
	}

	func testAHangUpReachesTheGuardianAfterTheLastOrder() throws {
		let program = path("guardian")
		try "#!/bin/sh\ncd \"$(dirname \"$0\")\"\ncat <&3 > heard; printf 'V1 REFUSED 1\\n' >&3\n".write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		let bridge = try LauncherRoleProcess(["--owned-program-worker"], named: program), whole = try request("exit 0")
		bridge.say(whole + "CANCEL\n")
		bridge.hangUp()
		XCTAssertEqual(bridge.rest(), ["V1 REFUSED 1"])
		XCTAssertEqual(text("heard"), whole + "CANCEL\n")
		XCTAssertEqual(bridge.exit(), 0)
		bridge.end()
	}

	func testALargeRequestGoesThroughWhole() throws {
		let whole = try request("exit 0; " + String(repeating: "é", count: 200_000))
		let (said, exit) = try bridge("sleep 0.2; read -r request <&3; printf '%s' \"$request\" | wc -c | tr -d ' ' > heard; printf 'V1 REFUSED 1\\n' >&3", whole)
		XCTAssertEqual(said, ["V1 REFUSED 1"])
		XCTAssertEqual(exit, 0)
		XCTAssertEqual(text("heard"), "\(whole.utf8.count - 1)\n")
	}

	func testABridgeWithoutAProgramRefusesAtOnce() throws {
		let absent = try LauncherRoleProcess(["--owned-program-worker"], named: path("absent"))
		XCTAssertEqual(absent.rest(), ["V1 REFUSED \(ESTALE)"])
		XCTAssertEqual(absent.exit(), 0)
		absent.end()
		try Data("not a program".utf8).write(to: folder.appendingPathComponent("text"))
		let text = try LauncherRoleProcess(["--owned-program-worker"], named: path("text"))
		XCTAssertEqual(text.rest(), ["V1 REFUSED \(EACCES)"])
		text.end()
	}
}
