// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYRoleEdgeTests.swift

// ==============================================================================
// MODULE: Managed PTY Role Edge Tests
// DESCRIPTION:
// The bridge and the guardian as real processes: inherited signal settings, what
// the guardian's streams are, a word that never ends, an interface that stops
// reading and the last bytes of an installer that has already left.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYRoleEdgeTests: XCTestCase {
	private var home: URL!
	private var contents: URL { home.appendingPathComponent("Fixture.app/Contents") }
	private var program: String { contents.path + "/MacOS/Launcher" }
	private var source: String { contents.path + "/Resources/" + LuaSourceSelection.driverSubpath + "/ai/engine/ensure-mlx-deps.sh" }
	private var copies: String { ManagedPTYSource.root(home: home.path) }

	override func setUpWithError() throws {
		home = FileManager.default.temporaryDirectory.appendingPathComponent("pty-role-" + UUID().uuidString).resolvingSymlinksInPath()
		for folder in [contents.path + "/MacOS", contents.path + "/Frameworks", (source as NSString).deletingLastPathComponent] {
			try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		let original = try OwnedProgramForwardingTests.launcherExecutable().path
		if link(original, program) != 0 { try FileManager.default.copyItem(atPath: original, toPath: program) }
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: contents.appendingPathComponent("Frameworks/Sparkle.framework"))
		let information = ["CFBundleIdentifier": Identifiers.BundleIds.launcher + ".ptyrole", "CFBundleExecutable": "Launcher",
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
	private func guardian(_ words: String) throws -> LauncherRoleProcess {
		let role = try LauncherRoleProcess(["--managed-pty-guardian", "20000"], socket: true, at: program, changes: ["HOME": home.path])
		role.say(words)
		return role
	}
	private func ran() -> Bool { FileManager.default.fileExists(atPath: home.path + "/ran") }
	/// The fields of its one line.
	private func end(_ role: LauncherRoleProcess, line: UInt = #line) -> [Int] {
		let fields = role.next()?.split(separator: " ").map(String.init) ?? []
		XCTAssertEqual(role.exit(), 0, line: line)
		role.end()
		return fields.dropFirst().compactMap { Int($0) }
	}

	// ===== The guardian =====

	func testAnInheritedIgnoredChildSignalDoesNotLoseTheInstallersEnd() throws {
		let words = try request("exit 7\n") + now
		let former = signal(SIGCHLD, SIG_IGN)
		let started = Result { try guardian(words) }
		signal(SIGCHLD, former)
		XCTAssertEqual(end(try started.get()).prefix(3), [7, 7, 1])
	}

	/// While its reader rests, a full guardian has nothing to do: it waits, whatever the terminal still holds.
	func testAGuardianSleepsWhileNobodyReadsALongOutput() throws {
		let size = 400_000, turns = 6, rest = LauncherTimings.testGuardianSettle.seconds * Double(turns)
		var shown = 0
		let used = try ProcessorTime.ofChildren {
			let role = try self.guardian(try self.request("head -c \(size) /dev/zero\n") + self.now)
			for _ in 0..<turns { usleep(LauncherTimings.testGuardianSettle.microseconds) }
			var bytes = [UInt8](repeating: 0, count: 65_536)
			while case let count = Darwin.read(role.output, &bytes, bytes.count), count > 0 { shown += count }
			XCTAssertEqual(self.end(role).prefix(4), [0, 0, 1, size])
		}
		XCTAssertEqual(shown, size)
		XCTAssertLessThan(used, rest / 2)
	}

	func testBytesThatEndNoWordStopNothing() throws {
		let role = try guardian(try request("echo ran > \"$HOME/ran\"; sleep 0.5; exit 7\n") + now)
		LeaseGuardianFixture.until("the installer runs") { ran() }
		role.say("x")
		XCTAssertEqual(end(role).prefix(3), [7, 7, 1])
	}

	func testCopiesLeftByAGuardianThatIsGoneAreRemovedOnTheWay() throws {
		let left = copies + "/op.\(try EndedProcess.identifier()).left"
		try FileManager.default.createDirectory(atPath: left, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		XCTAssertEqual(chmod(copies, 0o700), 0)
		XCTAssertEqual(end(try guardian(try request("exit 0\n") + now)).prefix(3), [0, 0, 1])
		XCTAssertFalse(FileManager.default.fileExists(atPath: left))
	}

	/// An interface that no longer reads cannot keep a stopped installer alive.
	func testAStopIsObeyedWhileNobodyReadsTheOutput() throws {
		let role = try guardian(try request("echo ran > \"$HOME/ran\"; while :; do printf '%01000d' 0; done\n") + now)
		LeaseGuardianFixture.until("the installer runs") { ran() }
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		role.say("CANCEL\n")
		XCTAssertEqual(end(role).dropFirst().prefix(2), [130, 1])
	}

	func testALateReaderGetsTheLastBytesOfAnInstallerThatLeft() throws {
		let size = 100_000
		let role = try guardian(try request("head -c \(size) /dev/zero | tr '\\0' x; exit 3\n") + now)
		for _ in 0..<3 { usleep(LauncherTimings.testGuardianSettle.microseconds) }
		var shown = 0, bytes = [UInt8](repeating: 0, count: 65_536)
		while shown < size {
			let count = Darwin.read(role.output, &bytes, bytes.count)
			guard count > 0 else { break }
			shown += count
		}
		XCTAssertEqual(shown, size)
		let fields = end(role)
		XCTAssertEqual(fields.prefix(4), [3, 3, 1, size])
		XCTAssertLessThan(fields.last ?? .max, 900, "the time it lived, not the time it was read")
	}

	// ===== The bridge, with a script as its guardian =====

	private func bridge(_ script: String, milliseconds: String = "20000", ignoringChildren: Bool = false) throws -> Int32? {
		let guardian = home.path + "/guardian"
		try "#!/bin/sh\nread -r request <&3; read -r clock <&3\n\(script)\n".write(toFile: guardian, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(guardian, 0o755), 0)
		let receipt = home.path + "/receipt"
		unlink(receipt)
		XCTAssertTrue(FileManager.default.createFile(atPath: receipt, contents: Data(), attributes: [.posixPermissions: 0o600]))
		let words = try request("exit 0\n", milliseconds: Int(milliseconds) ?? 0)
		let former = ignoringChildren ? signal(SIGCHLD, SIG_IGN) : nil
		let started = Result { try LauncherRoleProcess(["--managed-pty-worker", milliseconds], named: guardian) }
		if ignoringChildren { signal(SIGCHLD, former) }
		let role = try started.get()
		defer { role.end() }
		role.say(words)
		return role.exit()
	}

	func testTheLongestBudgetIsAdmitted() throws {
		XCTAssertEqual(try bridge("echo 'RETIRED 0 0 1 1 1' >&3", milliseconds: String(Int32.max)), 0)
	}

	func testAnInheritedIgnoredChildSignalDoesNotFailTheBridge() throws {
		XCTAssertEqual(try bridge("echo 'RETIRED 0 0 1 1 1' >&3", ignoringChildren: true), 0)
	}

	func testAGuardianThatAnswersLaterIsWaitedFor() throws {
		XCTAssertEqual(try bridge("sleep 0.3; echo 'RETIRED 0 0 1 1 1' >&3"), 0)
	}

	/// Its input is the empty device and its errors go nowhere: both can be used.
	func testAGuardianHasAStandardInputAndErrorOutput() throws {
		XCTAssertEqual(try bridge("cat || exit 3; echo probe >&2 || exit 3; echo 'RETIRED 0 0 1 1 1' >&3"), 0)
	}

	func testAnAdmissionThatIsNeitherYesNorNoLeavesNoReceipt() throws {
		XCTAssertEqual(try bridge("echo 'RETIRED 0 9 2 1 1' >&3"), 74)
		XCTAssertEqual(try String(contentsOfFile: home.path + "/receipt", encoding: .utf8), "")
	}

	func testALeaverWithStatus128WasNotKilled() throws {
		XCTAssertEqual(try bridge("echo 'RETIRED 128 128 1 0 12' >&3"), 128)
	}

	/// The stop is said once, however long the guardian takes to obey. The listener inherits the
	/// worker's ignored SIGTERM on a Mac: only SIGKILL ends it.
	func testAStopIsSaidOnce() throws {
		let words = home.path + "/words"
		XCTAssertEqual(try bridge("cat <&3 > '\(words)' & listener=$!; sleep 2; kill -9 $listener; wait $listener; echo 'RETIRED 0 0 1 1 1' >&3",
			milliseconds: "1000"), 124)
		XCTAssertEqual(try String(contentsOfFile: words, encoding: .utf8), "CANCEL\n")
	}
}
