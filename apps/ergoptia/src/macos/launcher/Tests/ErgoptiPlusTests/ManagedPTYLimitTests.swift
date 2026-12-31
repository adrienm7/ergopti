// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYLimitTests.swift

// ==============================================================================
// MODULE: Managed PTY Limit Tests
// DESCRIPTION:
// The guardian of an installer in a poor place: hardly any file left to open, no
// output, single bytes on the terminal, a terminal the installer lets go. Whatever
// the system refuses, the guardian answers once and leaves no copy behind.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYLimitTests: XCTestCase {
	private var home: URL!
	private var contents: URL { home.appendingPathComponent("Fixture.app/Contents") }
	private var program: String { contents.path + "/MacOS/Launcher" }
	private var source: String { contents.path + "/Resources/" + LuaSourceSelection.driverSubpath + "/ai/engine/ensure-mlx-deps.sh" }
	private var copies: String { ManagedPTYSource.root(home: home.path) }
	private let idle: TimeInterval = 0.8

	override func setUpWithError() throws {
		home = FileManager.default.temporaryDirectory.appendingPathComponent("pty-limit-" + UUID().uuidString).resolvingSymlinksInPath()
		for folder in [contents.path + "/MacOS", contents.path + "/Frameworks", (source as NSString).deletingLastPathComponent] {
			try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		let original = try OwnedProgramForwardingTests.launcherExecutable().path
		if link(original, program) != 0 { try FileManager.default.copyItem(atPath: original, toPath: program) }
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: contents.appendingPathComponent("Frameworks/Sparkle.framework"))
		let information = ["CFBundleIdentifier": Identifiers.BundleIds.launcher + ".ptylimit", "CFBundleExecutable": "Launcher",
			"CFBundlePackageType": "APPL", "CFBundleVersion": "1"]
		try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

	private func request(_ script: String, milliseconds: Int = 20_000) throws -> String {
		try script.write(toFile: source, atomically: true, encoding: .utf8)
		let hash = SHA256.hash(data: Data(script.utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "source_path": source, "source_sha256": hash, "environment": [["PROJECT_ROOT", home.path]],
			"timeout_ms": milliseconds, "receipt_path": home.path + "/receipt", "nonce": "a-nonce"]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	private var now: String { String(ProcessInfo.processInfo.systemUptime) + "\n" }
	private func guardian(_ words: String, milliseconds: Int = 20_000) throws -> LauncherRoleProcess {
		let role = try LauncherRoleProcess(["--managed-pty-guardian", String(milliseconds)], socket: true, at: program, changes: ["HOME": home.path])
		role.say(words)
		return role
	}
	/// The guardian started by a shell that first runs `setting`.
	private func guardian(after setting: String, _ words: String) throws -> LauncherRoleProcess {
		let role = try LauncherRoleProcess(["-c", setting + "; exec \"$0\" --managed-pty-guardian 20000", program], socket: true,
			at: "/bin/sh", changes: ["HOME": home.path])
		role.say(words)
		return role
	}
	private func text(_ name: String) -> String? { try? String(contentsOfFile: home.path + "/" + name, encoding: .utf8) }
	private func shown(_ role: LauncherRoleProcess) -> Data {
		var all = Data(), bytes = [UInt8](repeating: 0, count: 65_536)
		while case let count = Darwin.read(role.output, &bytes, bytes.count), count > 0 { all.append(contentsOf: bytes.prefix(count)) }
		return all
	}

	/// From too few files to start at all, one more at a time, up to enough for the installer to run.
	func testWhateverCannotBeOpenedTheGuardianAnswersAndLeavesNoCopy() throws {
		let words = try request("echo ran > \"$HOME/ran\"\n")
		var answers: [String] = []
		for files in 4..<64 {
			let role = try guardian(after: "ulimit -n \(files)", words + now)
			let said = role.rest(), exit = role.exit()
			role.end()
			// Until its first answer it could not even be loaded.
			if answers.isEmpty && said.isEmpty { continue }
			XCTAssertEqual(said.count, 1, "\(files) files: \(said)")
			XCTAssertEqual(exit, 0, "\(files) files")
			XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: copies), [], "\(files) files")
			answers.append(said.first ?? "")
			if text("ran") != nil { break }
		}
		XCTAssertEqual(text("ran"), "ran\n")
		// The shell of a Mac still says on the terminal that it lacks files for itself.
		XCTAssertEqual(answers.last?.hasPrefix("RETIRED 0 0 1 "), true, "\(answers)")
		let enough = try guardian(after: "ulimit -n 64", words + now)
		XCTAssertEqual(enough.rest().first?.hasPrefix("RETIRED 0 0 1 0 "), true)
		XCTAssertEqual(enough.exit(), 0)
		enough.end()
		XCTAssertTrue(answers.contains("RETIRED 64 64 0 0 -1"), "the copy could not be made: \(answers)")
		XCTAssertTrue(answers.contains("RETIRED 74 74 1 0 -1"), "the terminal could not be made: \(answers)")
	}

	func testAGuardianWithoutAnOutputStartsNothing() throws {
		let role = try guardian(after: "exec >&-", try request("echo ran > \"$HOME/ran\"\n") + now)
		XCTAssertEqual(role.rest(), [])
		XCTAssertEqual(role.exit(), 74)
		XCTAssertNil(text("ran"))
		role.end()
	}

	/// The clock is a line like the request, and bounded like it.
	func testAClockLineOfTheWholeLimitIsRead() throws {
		let words = try request("exit 0\n")
		for (size, status) in [(65_536, Int32(0)), (65_537, 74)] {
			let time = String(ProcessInfo.processInfo.systemUptime)
			let role = try guardian(words + String(repeating: "0", count: size - time.utf8.count) + time + "\n")
			XCTAssertEqual(role.exit(), status, "\(size)")
			role.end()
		}
	}

	/// A driver that has gone cannot hear the end: the role then fails, whatever that end was.
	func testAnEndNobodyHearsIsAFailure() throws {
		let running = "echo ran > \"$HOME/ran\"; sleep 60\n"
		let swapped = "rm -f \"$0\"; echo other > \"$0\"; " + running
		for script in [running, swapped] {
			let role = try guardian(try request(script) + now)
			let limit = ProcessInfo.processInfo.systemUptime + 20
			while text("ran") != "ran\n" && ProcessInfo.processInfo.systemUptime < limit { usleep(LauncherTimings.testPoll.microseconds) }
			XCTAssertEqual(text("ran"), "ran\n")
			role.vanish()
			XCTAssertEqual(role.exit(), 74, script)
			role.end()
			unlink(home.path + "/ran")
		}
	}

	/// Once stopped, an installer has nothing more to show: its page is gone.
	func testNothingIsShownAfterAStop() throws {
		let role = try guardian(try request("trap 'echo late; echo late; exit 5' TERM\necho early\nwhile :; do sleep 0.01; done\n") + now)
		var first = [UInt8](repeating: 0, count: 5)
		XCTAssertEqual(Darwin.read(role.output, &first, first.count), first.count)
		role.say("CANCEL\n")
		let rest = String(decoding: shown(role), as: UTF8.self)
		XCTAssertFalse(rest.contains("late"), rest)
		XCTAssertEqual(role.rest().first?.contains(" 130 1 "), true)
		role.end()
	}

	/// Its reader rests for a while: the last pieces are kept for it, all of them.
	func testALongOutputWaitsForAReaderThatRests() throws {
		let size = 400_000
		let role = try guardian(try request("head -c \(size) /dev/zero\n") + now)
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		XCTAssertEqual(shown(role).count, size)
		XCTAssertEqual(role.next()?.hasPrefix("RETIRED 0 0 1 \(size) "), true)
		role.end()
	}

	/// From its start to its end, in thousandths of a second.
	func testTheTimeAnInstallerTookIsSaid() throws {
		let role = try guardian(try request("sleep 0.3; exit 128\n") + now)
		let words = try XCTUnwrap(role.rest().first).split(separator: " ").map(String.init)
		XCTAssertEqual(words.prefix(5), ["RETIRED", "128", "128", "1", "0"])
		let took = try XCTUnwrap(words.last.flatMap { Int($0) })
		XCTAssertGreaterThanOrEqual(took, 300)
		XCTAssertLessThan(took, 15_000)
		role.end()
	}

	func testSingleBytesAreShownOnceEach() throws {
		let role = try guardian(try request("for c in a b c; do printf $c; sleep 0.1; done\n") + now)
		XCTAssertEqual(String(decoding: shown(role), as: UTF8.self), "abc")
		XCTAssertEqual(role.next()?.hasPrefix("RETIRED 0 0 1 3 "), true)
		role.end()
	}

	/// The driver's process list then names the shell that runs the installer.
	func testAnInstallerRunsUnderTheNameOfItsShell() throws {
		let role = try guardian(try request("ps -o args= -p $$ > \"$HOME/name\"\n") + now)
		XCTAssertEqual(role.rest().first?.hasPrefix("RETIRED 0 0 "), true)
		XCTAssertEqual(text("name")?.hasPrefix("/bin/bash /"), true, text("name") ?? "")
		role.end()
	}

	/// The longest budget is 24 days: a thousandth of it is more than half an hour.
	func testAnInstallerIsToldItsBudgetToTheThousandth() throws {
		let budget = Int(Int32.max)
		let role = try guardian(try request("echo $ERGOPTI_BOOTSTRAP_TIMEOUT_MS > \"$HOME/told\"\n", milliseconds: budget) + now, milliseconds: budget)
		XCTAssertEqual(role.rest().first?.hasPrefix("RETIRED 0 0 "), true)
		let told = try XCTUnwrap(text("told").flatMap { Int($0.trimmingCharacters(in: .newlines)) })
		XCTAssertLessThanOrEqual(told, budget)
		XCTAssertGreaterThan(told, budget - 60_000)
		role.end()
	}

	/// The first process may have started within the first second of the machine.
	func testAStartInTheFirstSecondOfTheMachineCounts() throws {
		let budget = Int(Int32.max)
		let role = try guardian(try request("exit 7\n", milliseconds: budget) + "0.5\n", milliseconds: budget)
		XCTAssertEqual(role.rest().first?.hasPrefix("RETIRED 7 7 1 "), true)
		role.end()
	}

	// MARK: - While nothing happens

	func testAGuardianSleepsWhileItsInstallerDoes() throws {
		for letsGo in [false, true] {
			let script = (letsGo ? "exec > /dev/null 2>&1 < /dev/null\n" : "") + "sleep \(idle)\n"
			let used = try ProcessorTime.ofChildren {
				let role = try self.guardian(try self.request(script) + self.now)
				XCTAssertEqual(role.rest().first?.hasPrefix("RETIRED 0 0 1 "), true)
				XCTAssertEqual(role.exit(), 0)
				role.end()
			}
			XCTAssertLessThan(used, idle / 2, "lets its terminal go: \(letsGo)")
		}
	}

	/// The guardian wakes for each piece; at one piece a turn this would last a quarter of a minute.
	func testALongOutputIsShownAsItComes() throws {
		let size = 3_000_000, begun = ProcessInfo.processInfo.systemUptime
		let role = try guardian(try request("head -c \(size) /dev/zero\n") + now)
		XCTAssertEqual(shown(role).count, size)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - begun, 7)
		role.end()
	}
}
