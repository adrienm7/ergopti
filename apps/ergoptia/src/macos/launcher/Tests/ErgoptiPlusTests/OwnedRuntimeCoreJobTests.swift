// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreJobTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Job Tests
// DESCRIPTION:
// The Core's process is found in what launchctl prints, and only for the exact
// job this product installed: its description is changed one line at a time, and
// so is the service file it was loaded from.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreJobTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private let label = Identifiers.ServiceLabels.macosCore
	private var plist: String { "/Library/LaunchDaemons/\(label).plist" }
	private let program = "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)/Runtime/\(Identifiers.App.name)-Remap-Core.app/Contents/MacOS/\(Identifiers.App.name)-Remap-Core"

	/// What launchctl prints for the running job, close to a real Mac's.
	private var printed: [String] {
		["system/\(label) = {", "\tactive count = 1", "\tpath = \(plist)", "\ttype = LaunchDaemon", "\tstate = running", "",
		 "\tprogram = \(program)", "\targuments = {", "\t\t\(program)", "\t}", "", "\tdefault environment = {",
		 "\t\tPATH => /usr/bin:/bin:/usr/sbin:/sbin", "\t\tpid = 9", "\t}", "", "\tpid = 4321", "\tendpoints = {", "\t\t\"x\" = {",
		 "\t\t\tstate = active", "\t\t}", "\t}", "}", ""]
	}
	private func pid(_ lines: [String]) -> pid_t? { OwnedRuntimeCoreServiceOwner.fixtureJobPID(lines.joined(separator: "\n")) }
	private func pid(replacing line: String, with other: [String]) -> pid_t? {
		pid(printed.flatMap { $0.trimmingCharacters(in: .whitespaces) == line ? other : [$0] })
	}

	func testTheRunningJobGivesItsProcess() {
		XCTAssertEqual(pid(printed), 4321)
		XCTAssertEqual(pid(printed.dropLast()), 4321, "without a last line end")
		XCTAssertEqual(pid(printed + ["", ""]), 4321)
		XCTAssertEqual(pid(replacing: "pid = 4321", with: ["\tpid = 1"]), 1)
		XCTAssertEqual(pid(replacing: "pid = 4321", with: ["\tpid = \(Int32.max)"]), Int32.max)
		XCTAssertEqual(pid(replacing: "arguments = {", with: ["\tcomment = a = b", "\targuments = {"]), 4321)
	}

	func testAJobOfAnotherNameFileProgramOrStateIsNotOurs() {
		let changes: [(String, [String])] = [
			("system/\(label) = {", ["system/other = {"]), ("system/\(label) = {", ["x", "system/\(label) = {"]),
			("path = \(plist)", ["\tpath = /tmp/\(label).plist"]), ("path = \(plist)", []),
			("state = running", ["\tstate = waiting"]), ("state = running", []),
			("program = \(program)", ["\tprogram = /tmp/core"]), ("program = \(program)", []),
			("pid = 4321", []), ("pid = 4321", ["\tpid = "]), ("pid = 4321", ["\tpid = 0"]), ("pid = 4321", ["\tpid = -4321"]),
			("pid = 4321", ["\tpid = +4321"]), ("pid = 4321", ["\tpid = 43 21"]), ("pid = 4321", ["\tpid = 2147483648"]),
			("pid = 4321", ["\tpid = 4321/"]), ("pid = 4321", ["\tpid = 4321:"]), ("pid = 4321", ["\tpid 4321"]),
		]
		for (line, other) in changes { XCTAssertNil(pid(replacing: line, with: other), "\(line) → \(other)") }
	}

	func testALineSaidTwiceIsAmbiguous() {
		for line in ["path = \(plist)", "state = running", "program = \(program)", "pid = 4321"] {
			XCTAssertNil(pid(replacing: line, with: ["\t" + line, "\t" + line]), line)
		}
		XCTAssertEqual(pid(replacing: "type = LaunchDaemon", with: ["\ttype = a", "\ttype = b"]), 4321, "other lines are not read")
	}

	func testTheProgramRunsWithoutArguments() {
		func arguments(_ lines: [String]) -> pid_t? {
			let start = printed.firstIndex { $0.hasSuffix("arguments = {") }!
			return pid(Array(printed[...start]) + lines.map { "\t\t" + $0 } + Array(printed[(start + 2)...]))
		}
		XCTAssertEqual(arguments([program]), 4321)
		XCTAssertNil(arguments([]))
		XCTAssertNil(arguments([program, "--config"]))
		XCTAssertNil(arguments(["/tmp/core"]))
		XCTAssertNil(pid(replacing: "arguments = {", with: ["\targuments = {", "\t}", "\targuments = {"]), "a second list")
		XCTAssertEqual(pid(replacing: "arguments = {", with: ["\tother = {", "\t\targuments = {", "\t\t}", "\t}", "\targuments = {"]), 4321,
					   "the list of something inside the job is not the job's")
	}

	func testTheDescriptionIsWholeAndNothingFollowsIt() {
		for length in 0..<(printed.count - 1) { XCTAssertNil(pid(Array(printed.prefix(length))), "\(length)") }
		XCTAssertNil(pid(printed + ["system/other = {", "}"]))
		XCTAssertNil(pid(printed + ["}"]))
		XCTAssertNil(OwnedRuntimeCoreServiceOwner.fixtureJobPID(printed.joined(separator: "\n") + "\0"))
	}

	func testTheDescriptionIsBounded() {
		func nested(_ depth: Int) -> pid_t? {
			let inner = (0..<depth).map { _ in "x = {" } + Array(repeating: "}", count: depth)
			return pid(replacing: "type = LaunchDaemon", with: inner)
		}
		XCTAssertEqual(nested(7), 4321)
		XCTAssertNil(nested(8))
		let base = printed.joined(separator: "\n")
		let room = 131_072 - base.utf8.count
		XCTAssertEqual(OwnedRuntimeCoreServiceOwner.fixtureJobPID(base + String(repeating: "\n", count: room)), 4321)
		XCTAssertNil(OwnedRuntimeCoreServiceOwner.fixtureJobPID(base + String(repeating: "\n", count: room + 1)))
	}

	// ==================================
	// ===== 1.1) The service file ======
	// ==================================

	private func validates(_ change: (inout [String: Any]) -> Void = { _ in }) throws -> Bool {
		var fields = try XCTUnwrap(PropertyListSerialization.propertyList(from: OwnedRuntimeCoreProvisionOwner.fixturePlist(), format: nil) as? [String: Any])
		change(&fields)
		let bytes = try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
		do { try OwnedRuntimeCoreServiceOwner.fixtureValidatePlist(bytes); return true } catch {
			XCTAssertEqual(error as? OwnedRuntimeInstallFailure, .source)
			return false
		}
	}

	func testOnlyTheServiceFileAnInstallWritesIsAccepted() throws {
		XCTAssertTrue(try validates())
		// A runtime installed before the Core ran from the start of the Mac says so in its file.
		XCTAssertTrue(try validates { $0["RunAtLoad"] = false })
		let changes: [(String, Any?)] = [("Label", "other"), ("Label", nil), ("ProgramArguments", [program, "-x"]), ("ProgramArguments", ["/tmp/core"]),
			("ProgramArguments", nil), ("UserName", "nobody"), ("UserName", nil), ("RunAtLoad", "yes"), ("RunAtLoad", 0), ("RunAtLoad", 1), ("RunAtLoad", nil),
			("KeepAlive", true), ("KeepAlive", 0), ("KeepAlive", nil), ("WorkingDirectory", "/")]
		for (key, value) in changes { XCTAssertFalse(try validates { $0[key] = value }, "\(key) \(String(describing: value))") }
		let list = try PropertyListSerialization.data(fromPropertyList: ["x"], format: .xml, options: 0)
		XCTAssertThrowsError(try OwnedRuntimeCoreServiceOwner.fixtureValidatePlist(list))
		XCTAssertThrowsError(try OwnedRuntimeCoreServiceOwner.fixtureValidatePlist(Data("no".utf8)))
	}

	private func withFile(_ body: (URL) throws -> Void) throws {
		let parent = try OwnedRuntimeFixtureDirectory.create()
		defer { try? FileManager.default.removeItem(at: parent) }
		let file = parent.appendingPathComponent("service.plist")
		try Data("service".utf8).write(to: file)
		XCTAssertEqual(chmod(file.path, 0o644), 0)
		try body(file)
	}

	func testTheServiceFileIsHeldAsItWasRead() throws {
		let changes: [(String, OwnedRuntimeInstallFailure, (String) throws -> Void)] = [
			("another mode", .protection, { XCTAssertEqual(chmod($0, 0o664), 0) }),
			("a second name", .protection, { XCTAssertEqual(link($0, $0 + "2"), 0) }),
			("rewritten in place", .protection, { let file = try XCTUnwrap(FileHandle(forWritingAtPath: $0)); try file.write(contentsOf: Data("SERVICE".utf8)); try file.close() }),
			("longer", .protection, { let file = try XCTUnwrap(FileHandle(forWritingAtPath: $0)); try file.seekToEnd(); try file.write(contentsOf: Data("x".utf8)); try file.close() }),
			("replaced", .protection, { XCTAssertEqual(rename($0, $0 + "2"), 0); try Data("service".utf8).write(to: URL(fileURLWithPath: $0)) }),
			("removed", .protection, { XCTAssertEqual(unlink($0), 0) }),
		]
		let filesBefore = openFileCount()
		for (name, failure, change) in changes {
			try withFile { file in
				let held = try OwnedRuntimeCoreServicePlist.fixture(file: file)
				XCTAssertEqual(held.bytes, Data("service".utf8))
				XCTAssertNoThrow(try held.verify())
				try change(file.path)
				XCTAssertThrowsError(try held.verify(), name) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, failure, name) }
				XCTAssertTrue(held.retire())
				XCTAssertTrue(held.retire(), "retiring twice closes nothing")
			}
		}
		try withFile { file in
			let held = try OwnedRuntimeCoreServicePlist.fixture(file: file)
			XCTAssertTrue(held.retire())
			XCTAssertThrowsError(try held.verify()) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .cleanupPending) }
		}
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	func testAFileThatIsNotAServiceFileIsNotHeld() throws {
		let filesBefore = openFileCount()
		func assertRefused(_ expected: OwnedRuntimeInstallFailure, _ name: String, _ change: (URL) throws -> Void) throws {
			try withFile { file in
				try change(file)
				XCTAssertThrowsError(try OwnedRuntimeCoreServicePlist.fixture(file: file), name) {
					XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name)
				}
			}
		}
		try assertRefused(.source, "absent") { XCTAssertEqual(unlink($0.path), 0) }
		try assertRefused(.source, "empty") { XCTAssertEqual(truncate($0.path, 0), 0) }
		try assertRefused(.source, "too large") { XCTAssertEqual(truncate($0.path, 65_537), 0) }
		try assertRefused(.source, "a link") { XCTAssertEqual(rename($0.path, $0.path + "2"), 0); XCTAssertEqual(symlink($0.path + "2", $0.path), 0) }
		try assertRefused(.source, "a pipe") { XCTAssertEqual(unlink($0.path), 0); XCTAssertEqual(mkfifo($0.path, 0o644), 0) }
		try assertRefused(.protection, "writable by others") { XCTAssertEqual(chmod($0.path, 0o646), 0) }
		try withFile { file in
			XCTAssertEqual(truncate(file.path, 65_536), 0)
			XCTAssertEqual(try OwnedRuntimeCoreServicePlist.fixture(file: file).bytes.count, 65_536)
		}
		XCTAssertEqual(openFileCount(), filesBefore)
	}

	func testAServiceFileOfAnotherUserIsNotTheAdministrators() throws {
		try withFile { file in
			XCTAssertEqual(try OwnedRuntimeCoreServiceOwner.fixtureRejectedServicePlistInitialization(file: file), true)
		}
	}
#endif
}
