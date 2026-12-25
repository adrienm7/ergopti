// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLaunchctlChildTests.swift

// ==============================================================================
// MODULE: Owned Runtime Launchctl Child Tests
// DESCRIPTION:
// The process that runs launchctl for the installer, with a script of the test
// in its place: what it inherits, what it answers, and that a program which
// never ends is ended and collected.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLaunchctlChildTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var folder: URL!

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func program(_ script: String) throws -> String {
		let path = folder.appendingPathComponent("program " + UUID().uuidString).path
		try ("#!/bin/sh\n" + script + "\n").write(toFile: path, atomically: true, encoding: .utf8)
		XCTAssertEqual(chmod(path, 0o755), 0)
		return path
	}

	private func run(_ script: String, _ arguments: [String] = [], timeout: TimeInterval = 20) throws
		-> (status: Int32, text: String, timedOut: Bool) {
		let observed = try OwnedRuntimeCoreLaunchctl.fixtureChild(path: program(script), arguments: arguments, timeout: timeout)
		return (observed.status, String(decoding: observed.bytes, as: UTF8.self), observed.timedOut)
	}

	private func assertRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "", line: UInt = #line,
							   _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
	}

	func testItsAnswerIsItsStatusAndItsOutputAlone() throws {
		let descriptor = nextFreeDescriptor()
		let result = try run("printf '%s|' \"$@\"; echo hidden >&2; exit 113", ["print", "a b", ""])
		XCTAssertEqual(result.status, 113)
		XCTAssertEqual(result.text, "print|a b||")
		XCTAssertFalse(result.timedOut)
		XCTAssertEqual(try run(":").text, "")
		XCTAssertEqual(try run(":").status, 0)
		XCTAssertEqual(nextFreeDescriptor(), descriptor)
	}

	func testItInheritsNeitherInputNorVariablesNorFiles() throws {
		let open = Darwin.open("/dev/null", O_RDONLY)
		defer { Darwin.close(open) }
		let inherited = fcntl(open, F_DUPFD, 7)
		defer { Darwin.close(inherited) }
		XCTAssertEqual(setenv("ERGOPTI_TEST_INHERITED", "yes", 1), 0)
		defer { unsetenv("ERGOPTI_TEST_INHERITED") }
		let result = try run("read line; echo \"$line|$PATH|$LC_ALL|$ERGOPTI_TEST_INHERITED\"; "
			+ "if (: <&\(inherited)) 2>/dev/null; then echo open; else echo closed; fi")
		XCTAssertEqual(result.text, "|/usr/bin:/bin:/usr/sbin:/sbin|C|\nclosed\n")
	}

	func testALargeOutputIsReadWholeUpToItsLimit() throws {
		let limit = 131_072
		let print = "/usr/bin/head -c \"$1\" /dev/zero | /usr/bin/tr '\\0' x"
		XCTAssertEqual(try run(print, ["\(limit)"]).text, String(repeating: "x", count: limit))
		// One byte more ends the program at once, as a timeout does, so its answer is never used.
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertTrue(try run(print + "; exec sleep 60", ["\(limit + 1)"], timeout: 30).timedOut)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 15)
	}

	func testAProgramThatNeverEndsIsEndedAndCollected() throws {
		for script in ["echo begun; exec sleep 60", "trap '' TERM; echo begun; while :; do sleep 0.05; done"] {
			let started = ProcessInfo.processInfo.systemUptime
			let result = try run(script, timeout: 0.4)
			XCTAssertTrue(result.timedOut, script)
			XCTAssertEqual(result.text, "begun\n")
			XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 10)
			var status: Int32 = 0
			XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, "no child is left to collect")
		}
	}

	func testAProgramEndedByASignalAnswersNothing() {
		assertRefuses(.source) { _ = try run("kill -9 $$") }
	}

	func testAProgramIsAdmittedTwiceAndNotStartedOnceRefused() throws {
		let path = try program("echo ran > \"$0.mark\"")
		for refusedAt in [1, 2] {
			var asked = 0
			assertRefuses(.signature, "\(refusedAt)") {
				_ = try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: [], timeout: 5) { named, descriptor in
					asked += 1
					XCTAssertEqual(named, path)
					XCTAssertGreaterThan(descriptor, STDERR_FILENO)
					if asked == refusedAt { throw OwnedRuntimeInstallFailure.signature }
				}
			}
			XCTAssertEqual(asked, refusedAt)
			XCTAssertFalse(FileManager.default.fileExists(atPath: path + ".mark"))
		}
	}

	func testAProgramThatIsNotAFileOfItsNameIsRefused() throws {
		let path = try program(":")
		assertRefuses(.source, "absent") { _ = try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path + "x", arguments: [], timeout: 5) }
		XCTAssertEqual(symlink(path, path + "-link"), 0)
		assertRefuses(.source, "a link") { _ = try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path + "-link", arguments: [], timeout: 5) }
		assertRefuses(.source, "a cut argument") { _ = try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: ["a\0b"], timeout: 5) }
		XCTAssertEqual(chmod(path, 0o644), 0)
		assertRefuses(.source, "not a program") { _ = try OwnedRuntimeCoreLaunchctl.fixtureChild(path: path, arguments: [], timeout: 5) }
	}

	/// The installer runs as root: launchctl never receives a command outside this list.
	func testOnlyTheOwnedServicesAreEverNamedToLaunchctl() {
		let core = Identifiers.ServiceLabels.macosCore, keyboard = Identifiers.ServiceLabels.macosVirtualHid
		for arguments in [[], ["print"], ["print", "system"], ["print", "system/other"], ["remove", "system/" + core],
						  ["bootout", "system/" + keyboard], ["kickstart", "system/" + keyboard],
						  ["bootstrap", "system", "/tmp/\(core).plist"], ["print", "system/" + core, "extra"]] {
			assertRefuses(.source, "\(arguments)") { _ = try OwnedRuntimeCoreLaunchctl.run(arguments: arguments) }
		}
	}
#endif
}
