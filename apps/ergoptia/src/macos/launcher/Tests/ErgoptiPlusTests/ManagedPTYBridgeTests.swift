// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYBridgeTests.swift

// ==============================================================================
// MODULE: Managed PTY Bridge Tests
// DESCRIPTION:
// The bridge starts a guardian for an installer and writes a receipt that says
// how it ended. A script plays that guardian here: a receipt is written only for
// an exact end by a guardian that left well, whatever it says otherwise.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYBridgeTests: XCTestCase {
	private var folder: URL!
	private var receipt: String { path("receipt") }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("bridge " + UUID().uuidString).resolvingSymlinksInPath()
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func request(milliseconds: Int) throws -> String {
		let fields: [String: Any] = ["version": 1, "source_path": "/engine/ensure-mlx-deps.sh", "source_sha256": String(repeating: "0", count: 64),
			"environment": [["PROJECT_ROOT", "/a"]], "timeout_ms": milliseconds, "receipt_path": receipt, "nonce": "a-nonce"]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]), as: UTF8.self)
	}
	/// Starts the bridge; its guardian is this script, once it has read its two lines.
	private func start(_ script: String, milliseconds: Int = 20_000, asked: Int? = nil, freshReceipt: Bool = true) throws -> LauncherRoleProcess {
		for name in ["request", "heard", "errors"] { unlink(path(name)) }
		if freshReceipt {
			unlink(receipt)
			XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
		}
		let program = path("guardian")
		try """
		#!/bin/sh
		cd "$(dirname "$0")"
		echo "$@" > arguments; read -r request <&3; read -r clock <&3; printf '%s\\n%s\\n' "$request" "$clock" > request
		\(script)

		""".write(toFile: program, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(program, 0o755), 0)
		let bridge = try LauncherRoleProcess(["--managed-pty-worker", String(milliseconds)], named: program, errors: path("errors"))
		bridge.say(try request(milliseconds: asked ?? milliseconds) + "\n")
		return bridge
	}
	private func exit(_ script: String) throws -> Int32? {
		let bridge = try start(script)
		defer { bridge.end() }
		return bridge.exit()
	}

	func testAnEndIsWrittenOnTheReceiptWithEverythingThatWasProven() throws {
		XCTAssertEqual(try exit("echo installing; echo 'RETIRED 7 9 1 5 12' >&3"), 9)
		let written = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(FileManager.default.contents(atPath: receipt))) as? [String: Any])
		XCTAssertEqual(NSDictionary(dictionary: written), NSDictionary(dictionary: ["version": 1, "nonce": "a-nonce", "state": "retired", "group_retired": true,
			"guardian_reaped": true, "pty_eof": true, "handles_closed": true, "status_valid": true, "exit_status": 7, "worker_status": 9, "source_admitted": true]))
		XCTAssertEqual(text("arguments"), "--managed-pty-guardian 20000\n")
		let lines = try XCTUnwrap(text("request")).split(separator: "\n").map(String.init)
		XCTAssertEqual(lines.first, try request(milliseconds: 20_000))
		let clock = try XCTUnwrap(lines.last.flatMap(Double.init))
		XCTAssertLessThanOrEqual(clock, ProcessInfo.processInfo.systemUptime)
		XCTAssertGreaterThan(clock, ProcessInfo.processInfo.systemUptime - 60)
	}

	func testAnEndWithoutACauseOfItsOwnIsNamed() throws {
		func named(_ cause: String, _ milliseconds: Int, _ bytes: Int) -> String {
			"[PTY-WORKER] The installer \(cause) \(milliseconds) ms after it started, having written \(bytes) byte(s) to its terminal.\n"
		}
		let ends: [(String, Int32, String)] = [
			("0 0 1 0 12", 0, ""), ("7 7 1 3 12", 7, ""), ("7 7 1 0 12", 7, named("exited 7", 12, 0)), ("7 7 1 0 0", 7, named("exited 7", 0, 0)),
			("128 128 1 3 12", 128, ""), ("129 129 1 3 12", 129, named("was killed by signal 1, not sent by Ergopti", 12, 3)),
			("137 137 1 3 12", 137, named("was killed by signal 9, not sent by Ergopti", 12, 3)), ("64 64 0 0 -1", 64, ""), ("74 74 1 0 -1", 74, ""),
			("137 124 1 0 12", 124, ""), ("137 130 1 0 12", 130, ""), ("255 255 1 0 5", 255, named("was killed by signal 127, not sent by Ergopti", 5, 0)),
		]
		for (end, status, errors) in ends {
			XCTAssertEqual(try exit("echo 'RETIRED \(end)' >&3"), status, end)
			XCTAssertEqual(text("errors"), errors, end)
			XCTAssertEqual(text("receipt")?.contains("\"source_admitted\":\(end.hasPrefix("64") ? "false" : "true")"), true, end)
		}
	}

	func testAnEndThatIsNotExactLeavesAnEmptyReceipt() throws {
		let liars = ["RETIRED 0 0 0 0 0", "RETIRED 256 0 1 0 0", "RETIRED 0 256 1 0 0", "RETIRED -1 0 1 0 0", "RETIRED 0 -1 1 0 0", "RETIRED x 0 1 0 0",
			"RETIRED 0 x 1 0 0", "RETIRED 0 0 2 0 0", "RETIRED 0 0 1 -1 0", "RETIRED 0 0 1 x 0", "RETIRED 0 0 1 0 -2", "RETIRED 0 0 1 0 x",
			"RETIRED 0 0 1 0", "RETIRED 0 0 1 0 0 0", "retired 0 0 1 0 0", ""]
		for end in liars {
			XCTAssertEqual(try exit("echo '\(end)' >&3"), 74, end)
			XCTAssertEqual(text("receipt"), "", end)
		}
		let good = "echo 'RETIRED 0 0 1 0 0' >&3"
		for script in ["exit 0", "printf 'RETIRED 0 0 1 0 0' >&3", good + "; exit 3", good + "; kill -9 $$", "echo x >&3; cat <&3 >/dev/null; " + good, "printf '%0129d' 0 >&3; cat <&3 >/dev/null"] {
			XCTAssertEqual(try exit(script), 74, script)
			XCTAssertEqual(text("receipt"), "", script)
		}
	}

	func testAStopReachesTheGuardianOnce() throws {
		for signal in [SIGTERM, SIGINT, SIGHUP] {
			let bridge = try start("echo ready > heard; read -r word <&3; echo \"$word\" > heard; echo 'RETIRED 143 143 1 5 9' >&3")
			LeaseGuardianFixture.until("the guardian runs") { text("heard") == "ready\n" }
			XCTAssertEqual(kill(bridge.process, signal), 0)
			XCTAssertEqual(bridge.exit(), 130)
			XCTAssertEqual(text("heard"), "CANCEL\n")
			XCTAssertEqual(text("receipt")?.contains("\"worker_status\":130"), true)
			XCTAssertEqual(text("errors"), "")
			bridge.end()
		}
	}

	func testATimeThatIsOverStopsTheInstaller() throws {
		let bridge = try start("read -r word <&3; echo \"$word\" > heard; echo 'RETIRED 143 143 1 5 9' >&3", milliseconds: 1_000)
		let began = Date()
		XCTAssertEqual(bridge.exit(), 124)
		XCTAssertLessThan(Date().timeIntervalSince(began), 10)
		XCTAssertEqual(text("heard"), "CANCEL\n")
		XCTAssertEqual(text("receipt")?.contains("\"worker_status\":124"), true)
		bridge.end()
	}

	func testOnlyAnEmptyPrivateReceiptStartsAnything() throws {
		let changes: [(String, () throws -> Void)] = [
			("absent", { XCTAssertEqual(unlink(self.receipt), 0) }),
			("already written", { try Data("x".utf8).write(to: URL(fileURLWithPath: self.receipt)) }),
			("readable by others", { XCTAssertEqual(chmod(self.receipt, 0o640), 0) }),
			("with a second name", { XCTAssertEqual(link(self.receipt, self.path("second")), 0) }),
			("a link", { XCTAssertEqual(rename(self.receipt, self.path("real")), 0); XCTAssertEqual(symlink(self.path("real"), self.receipt), 0) }),
			("a pipe", { XCTAssertEqual(unlink(self.receipt), 0); XCTAssertEqual(mkfifo(self.receipt, 0o600), 0) }),
		]
		for (name, change) in changes {
			for left in ["receipt", "second", "real"] { unlink(path(left)) }
			XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
			try change()
			let bridge = try start("echo 'RETIRED 0 0 1 0 0' >&3", freshReceipt: false)
			XCTAssertEqual(bridge.exit(), 64, name)
			XCTAssertNil(text("request"), "\(name): no guardian was started")
			bridge.end()
		}
	}

	func testAReceiptReplacedMeanwhileIsNotWritten() throws {
		XCTAssertEqual(try exit("rm receipt; echo foreign > receipt; echo 'RETIRED 0 0 1 0 0' >&3"), 74)
		XCTAssertEqual(text("receipt"), "foreign\n")
		XCTAssertEqual(try exit("rm receipt; echo 'RETIRED 0 0 1 0 0' >&3"), 74)
		XCTAssertNil(text("receipt"))
	}

	func testTheTimeIsSaidTwiceAlike() throws {
		let other = try start("exit 0", milliseconds: 20_000, asked: 19_999)
		XCTAssertEqual(other.exit(), 64)
		XCTAssertNil(text("request"))
		other.end()
		for arguments in [[], ["0"], ["-1"], ["x"], ["2147483648"], ["1", "2"]] {
			XCTAssertEqual(ManagedPTYWorker.run(arguments: ["launcher", "--managed-pty-worker"] + arguments), 64, "\(arguments)")
		}
		XCTAssertTrue(ManagedPTYWorker.handles(arguments: ["launcher", "--managed-pty-worker"]))
		XCTAssertTrue(ManagedPTYWorker.handles(arguments: ["launcher", "--managed-pty-guardian"]))
		XCTAssertFalse(ManagedPTYWorker.handles(arguments: ["launcher"]))
		XCTAssertFalse(ManagedPTYWorker.handles(arguments: ["--managed-pty-worker"]))
	}

	func testARequestThatNeverComesStartsNothing() throws {
		let silent = try LauncherRoleProcess(["--managed-pty-worker", "300"], named: path("absent"))
		XCTAssertEqual(silent.exit(), 64, "its time is over")
		silent.end()
		let gone = try LauncherRoleProcess(["--managed-pty-worker", "20000"], named: path("absent"))
		gone.say("half a request")
		gone.hangUp()
		XCTAssertEqual(gone.exit(), 64)
		gone.end()
		XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
		let absent = try LauncherRoleProcess(["--managed-pty-worker", "20000"], named: path("absent"))
		absent.say(try request(milliseconds: 20_000) + "\n")
		XCTAssertEqual(absent.exit(), 74, "no program to start")
		absent.end()
	}
}
