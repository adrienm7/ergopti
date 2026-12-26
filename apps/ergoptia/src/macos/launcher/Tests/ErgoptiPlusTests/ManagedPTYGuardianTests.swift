// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPTYGuardianTests.swift

// ==============================================================================
// MODULE: Managed PTY Guardian Tests
// DESCRIPTION:
// The process that runs an installer in a terminal of its own. The test holds
// the other end of its socket: it checks when nothing starts, what the installer
// is told, what stops it, and the one line that says how it ended.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class ManagedPTYGuardianTests: XCTestCase {
	private var home: URL!
	private var contents: URL { home.appendingPathComponent("Fixture.app/Contents") }
	private var program: String { contents.path + "/MacOS/Launcher" }
	private var source: String { contents.path + "/Resources/" + LuaSourceSelection.driverSubpath + "/ai/engine/ensure-mlx-deps.sh" }
	private var copies: String { ManagedPTYSource.root(home: home.path) }

	override func setUpWithError() throws {
		home = FileManager.default.temporaryDirectory.appendingPathComponent("guardian-" + UUID().uuidString).resolvingSymlinksInPath()
		for folder in [contents.path + "/MacOS", contents.path + "/Frameworks", (source as NSString).deletingLastPathComponent] {
			try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		let original = try OwnedProgramForwardingTests.launcherExecutable().path
		if link(original, program) != 0 { try FileManager.default.copyItem(atPath: original, toPath: program) }
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: contents.appendingPathComponent("Frameworks/Sparkle.framework"))
		let information = ["CFBundleIdentifier": Identifiers.BundleIds.launcher + ".guardian", "CFBundleExecutable": "Launcher", "CFBundlePackageType": "APPL", "CFBundleVersion": "1"]
		try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

	private func text(_ name: String) -> String? { try? String(contentsOf: home.appendingPathComponent(name), encoding: .utf8) }
	private func request(_ script: String, milliseconds: Int = 20_000, digest: String? = nil, path: String? = nil) throws -> String {
		try script.write(toFile: source, atomically: true, encoding: .utf8)
		let hash = SHA256.hash(data: Data(script.utf8)).map { String(format: "%02x", $0) }.joined()
		let fields: [String: Any] = ["version": 1, "source_path": path ?? source, "source_sha256": digest ?? hash, "environment": [["PROJECT_ROOT", home.path]],
			"timeout_ms": milliseconds, "receipt_path": home.path + "/receipt", "nonce": "a-nonce"]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n"
	}
	private var now: String { String(ProcessInfo.processInfo.systemUptime) + "\n" }
	private func guardian(_ words: String, milliseconds: Int = 20_000, _ changes: [String: String] = [:]) throws -> LauncherRoleProcess {
		let guardian = try LauncherRoleProcess(["--managed-pty-guardian", String(milliseconds)], socket: true, at: program, changes: ["HOME": home.path].merging(changes) { $1 })
		guardian.say(words)
		return guardian
	}
	/// Its one line, in fields.
	private func end(_ guardian: LauncherRoleProcess, line: UInt = #line) throws -> [Int] {
		let said = guardian.rest()
		XCTAssertEqual(said.count, 1, "\(said)", line: line)
		XCTAssertEqual(guardian.exit(), 0, line: line)
		guardian.end()
		let fields = said.first?.split(separator: " ").map(String.init) ?? []
		XCTAssertEqual(fields.first, "RETIRED", line: line)
		XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: copies)) ?? [], [], "no copy of the installer is left", line: line)
		return fields.dropFirst().compactMap { Int($0) }
	}

	func testAnInstallerRunsFromItsOwnCopyAndIsToldItsBudget() throws {
		let script = """
		tty > /dev/null || exit 9
		printf '%s\\n' "$0" "$ERGOPTI_BOOTSTRAP_SCRIPT_DIR" "$ERGOPTI_BOOTSTRAP_SNAPSHOT" "$PROJECT_ROOT" "$ERGOPTI_BOOTSTRAP_TIMEOUT_MS" "${BASH_ENV-none}" "${ENV-none}" > "$HOME/told"
		printf hello; sleep 0.2; exit 7

		"""
		try "echo foreign > \"$HOME/foreign\"\n".write(toFile: home.path + "/startup", atomically: true, encoding: .utf8)
		let guardian = try guardian(try request(script) + now, ["BASH_ENV": home.path + "/startup", "ENV": home.path + "/startup", "ERGOPTI_BOOTSTRAP_TIMEOUT_MS": "9"])
		var shown = [UInt8](repeating: 0, count: 64)
		let count = Darwin.read(guardian.output, &shown, shown.count)
		XCTAssertEqual(String(decoding: shown.prefix(max(0, count)), as: UTF8.self), "hello")
		let end = try end(guardian)
		XCTAssertEqual(end.prefix(4), [7, 7, 1, 5])
		XCTAssertGreaterThanOrEqual(end.last ?? 0, 200, "the time it ran")
		XCTAssertLessThan(end.last ?? 0, 20_000)
		let told = try XCTUnwrap(text("told")).split(separator: "\n").map(String.init)
		XCTAssertEqual(told.count, 7)
		XCTAssertTrue(told[0].hasPrefix(copies + "/op.") && told[0].hasSuffix("/ensure-mlx-deps.sh"), told[0])
		XCTAssertEqual([told[1], told[2], told[3], told[5], told[6]], [(source as NSString).deletingLastPathComponent, told[0], home.path, "none", "none"])
		let budget = try XCTUnwrap(Int(told[4]))
		XCTAssertLessThanOrEqual(budget, 20_000)
		XCTAssertGreaterThan(budget, 10_000)
		XCTAssertNil(text("foreign"))
	}

	func testAnyWordOrAHangUpStopsTheInstaller() throws {
		let script = "echo $$ > \"$HOME/ran\"; sleep 60\n"
		for word in ["CANCEL\n", "ACTIVATE\n", "\n", String(repeating: "A", count: 129), nil] {
			unlink(home.path + "/ran")
			let guardian = try guardian(try request(script) + now)
			LeaseGuardianFixture.until("the installer runs") { text("ran")?.hasSuffix("\n") == true }
			if let word { guardian.say(word) } else { guardian.hangUp() }
			let end = try end(guardian)
			XCTAssertEqual(end.count, 5, word ?? "a hang-up")
			XCTAssertEqual(end.dropFirst().prefix(3), [130, 1, 0], word ?? "a hang-up")
			XCTAssertGreaterThan(end.first ?? 0, 128)
			let process = try XCTUnwrap(text("ran").flatMap { pid_t($0.trimmingCharacters(in: .newlines)) })
			XCTAssertEqual(kill(process, 0), -1)
		}
	}

	/// Nobody can show the progress any more, nor stop the installer: it does not go on alone.
	func testAnInterfaceThatLeavesStopsTheInstaller() throws {
		let guardian = try guardian(try request("echo $$ > \"$HOME/ran\"; while :; do printf progress; sleep 0.01; done\n") + now)
		LeaseGuardianFixture.until("the installer runs") { text("ran")?.hasSuffix("\n") == true }
		guardian.stopListening()
		let end = try end(guardian)
		XCTAssertEqual(end.dropFirst().prefix(2), [130, 1])
		XCTAssertGreaterThan(end.first ?? 0, 128)
		let process = try XCTUnwrap(text("ran").flatMap { pid_t($0.trimmingCharacters(in: .newlines)) })
		XCTAssertEqual(kill(process, 0), -1)
	}

	/// A slow interface still gets every byte, more than the pipe and the guardian hold together.
	func testASlowInterfaceMissesNothing() throws {
		let size = 400_000
		let guardian = try guardian(try request("head -c \(size) /dev/zero | tr '\\0' x; echo ran > \"$HOME/ran\"; exit 3\n") + now)
		for _ in 0..<20 { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertNil(text("ran"), "it waits for its reader")
		var shown = Data(), bytes = [UInt8](repeating: 0, count: 65_536)
		while shown.count < size {
			let count = Darwin.read(guardian.output, &bytes, bytes.count)
			guard count > 0 else { break }
			shown.append(contentsOf: bytes.prefix(count))
		}
		XCTAssertEqual(shown.count, size)
		XCTAssertTrue(shown.allSatisfy { $0 == UInt8(ascii: "x") })
		XCTAssertEqual(try end(guardian).prefix(4), [3, 3, 1, size])
	}

	/// The copy is the guardian's to remove, but not what the installer put in its place.
	func testAnInstallerThatChangesItsCopyIsSaid() throws {
		XCTAssertEqual(try end(guardian(try request("rm -f \"$0\"; exit 0\n") + now)).prefix(3), [0, 0, 1], "it may remove it itself")
		let guardian = try guardian(try request("mv \"$0\" \"$HOME/moved\"; echo foreign > \"$0\"; exit 0\n") + now)
		XCTAssertEqual(guardian.rest(), ["RETIRED 74 74 1 0 -1"], "the end is not proven clean")
		XCTAssertEqual(guardian.exit(), 0)
		guardian.end()
		let left = try FileManager.default.subpathsOfDirectory(atPath: copies).filter { $0.hasSuffix(".sh") }
		XCTAssertEqual(left.count, 1)
		XCTAssertEqual(try String(contentsOfFile: copies + "/" + (left.first ?? ""), encoding: .utf8), "foreign\n")
	}

	func testTheTimeCountsFromTheFirstProcess() throws {
		let script = "echo ran > \"$HOME/ran\"; sleep 60\n"
		// Half a second is left of what the bridge was given.
		let guardian = try guardian(try request(script) + String(ProcessInfo.processInfo.systemUptime - 19.5) + "\n")
		let began = ProcessInfo.processInfo.systemUptime
		let late = try end(guardian)
		XCTAssertEqual(late.dropFirst().prefix(2), [124, 1])
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10)
		unlink(home.path + "/ran")
		let over = try self.guardian(try request(script) + String(ProcessInfo.processInfo.systemUptime - 21) + "\n")
		XCTAssertEqual(over.rest(), ["RETIRED 64 64 0 0 -1"], "nothing is left: not even the copy is made")
		XCTAssertNil(text("ran"))
		over.end()
	}

	func testARequestThatIsNotExactStartsNothing() throws {
		let script = "echo ran > \"$HOME/ran\"\n"
		for clock in ["x", "nan", "inf", "-1", "0", "", String(ProcessInfo.processInfo.systemUptime + 1_000)] {
			let guardian = try guardian(try request(script) + clock + "\n")
			XCTAssertEqual(guardian.rest(), [], clock)
			XCTAssertEqual(guardian.exit(), 74, clock)
			guardian.end()
		}
		for words in ["{}\n" + now, try request(script, milliseconds: 19_999) + now] {
			let guardian = try guardian(words)
			XCTAssertEqual(guardian.rest(), [])
			XCTAssertEqual(guardian.exit(), 74)
			guardian.end()
		}
		XCTAssertNil(text("ran"))
	}

	func testAnInstallerThatIsNotAdmittedNeverRuns() throws {
		let script = "echo ran > \"$HOME/ran\"\n"
		let foreign = home.path + "/ensure-mlx-deps.sh"
		try script.write(toFile: foreign, atomically: true, encoding: .utf8)
		for (name, words) in [("another place", try request(script, path: foreign)), ("other bytes", try request(script, digest: String(repeating: "0", count: 64)))] {
			let guardian = try guardian(words + now)
			XCTAssertEqual(try end(guardian), [64, 64, 0, 0, -1], name)
			XCTAssertNil(text("ran"), name)
		}
		let homeless = try guardian(try request(script) + now, ["HOME": "relative"])
		XCTAssertEqual(homeless.rest(), ["RETIRED 74 74 0 0 -1"])
		XCTAssertEqual(homeless.exit(), 0)
		homeless.end()
		XCTAssertNil(text("ran"))
	}

	func testOnlyTheCopiesOfGuardiansThatAreGoneAreSwept() throws {
		let gone = try EndedProcess.identifier()
		func leave(_ name: String, mode: mode_t = 0o700) throws {
			try FileManager.default.createDirectory(atPath: copies + "/" + name, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
			try Data("x".utf8).write(to: URL(fileURLWithPath: copies + "/" + name + "/installer.sh"))
			XCTAssertEqual(chmod(copies + "/" + name, mode), 0)
		}
		XCTAssertEqual(ManagedPTYSource.root(home: home.path), copies)
		try leave("op.\(gone).aaaaaa")
		XCTAssertEqual(chmod(copies, 0o700), 0)
		let kept = ["op.\(getpid()).aaaaaa", "op.1.aaaaaa", "op.0.aaaaaa", "op.-1.aaaaaa", "op.x.aaaaaa", "xx.\(gone).aaaaaa", "op.\(gone)", "op.\(gone).a.b"]
		for name in kept { try leave(name) }
		try leave("op.\(gone).opened", mode: 0o755)
		ManagedPTYSource.sweepStale(root: copies)
		XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: copies)), Set(kept + ["op.\(gone).opened"]))
		for name in kept { XCTAssertTrue(FileManager.default.fileExists(atPath: copies + "/" + name + "/installer.sh"), name) }
		XCTAssertEqual(chmod(copies, 0o755), 0)
		try leave("op.\(gone).again")
		ManagedPTYSource.sweepStale(root: copies)
		XCTAssertTrue(FileManager.default.fileExists(atPath: copies + "/op.\(gone).again/installer.sh"), "a folder others may read is not swept")
	}
}

/// The number of a process that has ended and been taken.
enum EndedProcess {
	static func identifier() throws -> pid_t {
		var child: pid_t = 0, arguments: [UnsafeMutablePointer<CChar>?] = [strdup("/bin/sh"), strdup("-c"), strdup("exit 0"), nil]
		defer { arguments.forEach { free($0) } }
		var environment: [UnsafeMutablePointer<CChar>?] = [nil]
		XCTAssertEqual(posix_spawn(&child, "/bin/sh", nil, nil, &arguments, &environment), 0)
		while waitpid(child, nil, 0) == -1 && errno == EINTR {}
		return child
	}
}
