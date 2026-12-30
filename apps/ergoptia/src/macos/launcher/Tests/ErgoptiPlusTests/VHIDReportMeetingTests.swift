// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportMeetingTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Meeting Tests
// DESCRIPTION:
// What the launcher does when something happens to its request: a file put in the
// place of its socket stays, a stop at the last moment opens no password prompt,
// and a helper that says too much or outlives its launcher is ended at once.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportMeetingTests: XCTestCase {
	private typealias Fixture = VHIDReportLauncherFixture
	private typealias Operation = OwnedVirtualHIDDaemonReportMainOperation
	private var fixture: VHIDReportLauncherFixture!
	private var before: Set<Int32> = []

	override func setUpWithError() throws {
		before = openDescriptors()
		fixture = try Fixture(root: VHIDReportFixture.folder())
		try XCTSkipUnless(fixture.system.isolate(), "the test program must lead its own session")
	}
	override func tearDownWithError() throws { try end() }
	private func end() throws { try fixture.remove(); fixture = nil; VHIDReportFixture.close(since: before) }
	private func renew() throws { try end(); fixture = try Fixture(root: VHIDReportFixture.folder()) }
	private func run() throws -> Int32 {
		try offMainThread { [system = fixture.system] in Operation.run(arguments: ["launcher", Fixture.role], in: system) }
	}
	private var place: URL { URL(fileURLWithPath: fixture.route).deletingLastPathComponent() }

	/// Somebody may put something else under the name of the socket or of its folder: it is not the launcher's to remove.
	func testWhatTookThePlaceOfTheMeetingStays() throws {
		fixture.prompted = { fixture in
			XCTAssertEqual(unlink(fixture.route), 0)
			try Data("foreign".utf8).write(to: URL(fileURLWithPath: fixture.route))
			return nil
		}
		XCTAssertEqual(try run(), 75)
		XCTAssertEqual(try String(contentsOfFile: fixture.route, encoding: .utf8), "foreign")
		try renew()

		var moved = ""
		fixture.prompted = { [unowned self] fixture in
			moved = fixture.root.path + "/moved"
			XCTAssertEqual(rename(place.path, moved), 0)
			XCTAssertEqual(mkdir(place.path, 0o700), 0)
			return nil
		}
		XCTAssertEqual(try run(), 75)
		XCTAssertTrue(FileManager.default.fileExists(atPath: place.path), "an empty folder of the same name")
		XCTAssertTrue(FileManager.default.fileExists(atPath: moved))
		XCTAssertFalse(FileManager.default.fileExists(atPath: moved + "/channel.sock"), "its own socket, wherever its folder went")
	}

	/// The prompt is ready but not shown yet: a stop at that moment is still in time.
	func testAStopJustBeforeThePromptOpensNone() throws {
		var operation: Operation?, opened = false
		let prompt = fixture.system.prompt
		fixture.system.prompt = { script in
			let ready = prompt(script)
			operation?.requestStop()
			return { opened = true; return ready?() }
		}
		operation = try offMainThread { [system = fixture.system] in Operation.acquire(in: system) }
		let request = try XCTUnwrap(operation)
		XCTAssertTrue(try offMainThread { request.start() })
		var answer = "pending"
		LeaseGuardianFixture.until("it ends") { answer = (try? offMainThread { String(describing: request.poll()) }) ?? ""; return answer != "pending" }
		XCTAssertEqual(answer, "unavailable")
		XCTAssertFalse(opened)
		XCTAssertTrue(request.retired())
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: fixture.root.path), ["Downloaded.app"])
	}

	/// The time allowed never runs out here: only what the helper does, or what happens to its launcher, ends it.
	func testAHelperThatMisbehavesIsEndedWithoutWaiting() throws {
		let mark = fixture.root.path + "/started"
		let cases: [(String, String, Bool)] = [
			("it complains", "echo no >&2", false), ("it says too much", "printf '%0200d' 0", false), ("its launcher is replaced", ":", true),
		]
		for (name, words, replaced) in cases {
			let path = fixture.root.path + "/started"
			try fixture.writeHelper("\(words); echo $$ > '\(path).new'; mv '\(path).new' '\(path)'; exec sleep 60")
			fixture.system.report.clock = { 1 }
			if replaced {
				DispatchQueue.global().async { [fixture] in
					while !FileManager.default.fileExists(atPath: path) { usleep(LauncherTimings.testFastPoll.microseconds) }
					fixture?.publisherUsers = (502, 502)
				}
			}
			XCTAssertNotEqual(try run(), 0, name)
			XCTAssertEqual(fixture.scripts, [], name)
			if let child = (try? String(contentsOfFile: path, encoding: .utf8)).flatMap({ pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }) {
				LeaseGuardianFixture.until("\(name): it is gone") { var status: Int32 = 0; _ = waitpid(child, &status, WNOHANG); return kill(child, 0) != 0 }
			}
			try renew()
		}
		XCTAssertFalse(FileManager.default.fileExists(atPath: mark))
	}

	/// The administrator's shell makes the stage in the product's own folder and checks the very program it copied.
	func testTheShellWorksInTheProductsFolderOnTheCopiedProgram() throws {
		let parent = "/Library/Application Support/\(kOwnedRuntimeSystemFolderName)", stage = URL(fileURLWithPath: parent + "/.runtime-installer-X/Helper.app")
		let program = Operation.stagedHelperProgram(source: "/from/Helper.app", stage: stage, requirement: "r", digest: "d") { "RUN " + $0 }
		let executable = stage.path + "/Contents/MacOS/\(Identifiers.App.name)-Runtime-Installer"
		// The whole program is quoted once more for the shell that receives it.
		let inner = program.replacingOccurrences(of: "'\"'\"'", with: "'")
		for part in ["/bin/mkdir -m 0755 '\(parent)'", "assert_directory '\(parent)'", "/usr/bin/shasum -a 256 '\(executable)'", "RUN \(executable)", "[ \"$task_digest\" = 'd' ]"] {
			XCTAssertTrue(inner.contains(part), part)
		}
	}
}
#endif
