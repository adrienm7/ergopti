// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianAgentTests.swift

// ==============================================================================
// MODULE: Lease Guardian Agent Tests
// DESCRIPTION:
// How the guardian is installed for its user: the one file launchd reads, when it
// is kept, replaced or removed, and what a launchctl that fails, hangs or lies
// leaves behind. launchctl is a script here; the files and the locks are real.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// Answers each command as told, and remembers them all.
private final class RecordedLaunchctl: GuardianLaunchctlRunning {
	var answers: [Bool], calls: [[String]] = []
	/// Runs while launchctl works on its n-th command.
	var during: [Int: () -> Void] = [:]
	init(_ answers: Bool...) { self.answers = answers }
	func run(arguments: [String]) -> Bool {
		during[calls.count]?()
		calls.append(arguments)
		return answers.isEmpty ? false : answers.removeFirst()
	}
	var words: [String] { calls.map { $0[0] } }
}

final class LeaseGuardianAgentTests: XCTestCase {
	private let executable = "/Applications/A & \"B\" <c>'s.app/Contents/MacOS/Launcher"
	private let target = "gui/\(getuid())/" + kRemapGuardianLabel
	private var fixture: LeaseGuardianFixture!
	private var folder: String { fixture.home.path + "/Library/LaunchAgents" }
	private var plist: String { folder + "/" + kRemapGuardianPlistName }
	private var installed: Data { Data(legacyGuardianPlist(executablePath: executable).utf8) }

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws { try fixture.removeOnceIdle() }

	private func install(_ data: Data? = nil) throws {
		try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		try (data ?? installed).write(to: URL(fileURLWithPath: plist))
	}
	private func ensure(_ run: RecordedLaunchctl, healthy: Bool = true) -> Bool {
		ensureLegacyRemapGuardianRegistered(executablePath: executable, runner: run, homeDirectory: fixture.home.path, guardianHealth: { _ in healthy })
	}

	func testTheAgentNamesThisProgramWhateverItsPathHolds() throws {
		let read = try PropertyListSerialization.propertyList(from: installed, format: nil)
		let agent = try XCTUnwrap(read as? [String: Any])
		XCTAssertEqual(agent["ProgramArguments"] as? [String], [executable, kKarabinerLeaseGuardianFlag])
		XCTAssertEqual(agent["Label"] as? String, kRemapGuardianLabel)
		XCTAssertEqual(agent["RunAtLoad"] as? Bool, true)
		XCTAssertEqual(agent["KeepAlive"] as? Bool, true)
	}

	func testAnAgentAlreadyRunningIsKept() throws {
		try install()
		let run = RecordedLaunchctl(true)
		XCTAssertTrue(ensure(run))
		XCTAssertEqual(run.calls, [["print", target]])
	}

	func testAnAbsentAgentIsWrittenThenStarted() throws {
		let run = RecordedLaunchctl(false, true, true)
		XCTAssertTrue(ensure(run))
		XCTAssertEqual(run.calls, [["print", target], ["bootstrap", "gui/\(getuid())", plist], ["print", target]])
		XCTAssertEqual(FileManager.default.contents(atPath: plist), installed)
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder), [kRemapGuardianPlistName], "no temporary file is left")
		var attributes = stat()
		XCTAssertEqual(lstat(plist, &attributes), 0)
		XCTAssertEqual(attributes.st_mode & 0o777, 0o600)
	}

	func testALoadedAgentIsReplacedWhenItIsNotThisOneOrNotWell() throws {
		try install(Data("another".utf8))
		let stale = RecordedLaunchctl(true, true, true, true)
		XCTAssertTrue(ensure(stale))
		XCTAssertEqual(stale.words, ["print", "bootout", "bootstrap", "print"])
		XCTAssertEqual(stale.calls[1], ["bootout", target])
		XCTAssertEqual(FileManager.default.contents(atPath: plist), installed)
		let ill = RecordedLaunchctl(true, true, true, true)
		XCTAssertFalse(ensure(ill, healthy: false), "still not well after its restart")
		XCTAssertEqual(ill.words, ["print", "bootout", "bootstrap", "print"])
	}

	func testEachRefusalOfLaunchctlIsAFailure() throws {
		let kept = Data("another".utf8)
		try install(kept)
		let held = RecordedLaunchctl(true, false)
		XCTAssertFalse(ensure(held), "the old agent would not leave")
		XCTAssertEqual(held.words, ["print", "bootout"])
		XCTAssertEqual(FileManager.default.contents(atPath: plist), kept, "its file is not touched")
		let refused = RecordedLaunchctl(false, false, false)
		XCTAssertFalse(ensure(refused))
		XCTAssertEqual(refused.words, ["print", "bootstrap", "print"])
		XCTAssertTrue(ensure(RecordedLaunchctl(false, false, true, true)), "a refused start of an agent that is there anyway")
		XCTAssertFalse(ensure(RecordedLaunchctl(false, true, false)), "started, then gone")
	}

	func testAFolderThatIsALinkReceivesNothing() throws {
		try FileManager.default.createDirectory(atPath: fixture.home.path + "/Library", withIntermediateDirectories: true)
		let elsewhere = fixture.home.path + "/elsewhere"
		try FileManager.default.createDirectory(atPath: elsewhere, withIntermediateDirectories: false)
		XCTAssertEqual(symlink(elsewhere, folder), 0)
		let run = RecordedLaunchctl(false, true, true)
		XCTAssertFalse(ensure(run))
		XCTAssertEqual(run.words, ["print"])
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: elsewhere), [])
	}

	func testOnlyThisProgramsAgentIsRemoved() throws {
		func remove(_ run: RecordedLaunchctl) -> Bool {
			removeLegacyRemapGuardian(executablePath: executable, runner: run, homeDirectory: fixture.home.path)
		}
		let absent = RecordedLaunchctl()
		XCTAssertTrue(remove(absent), "nothing to remove")
		XCTAssertEqual(absent.calls, [])
		try install(Data("another".utf8))
		let foreign = RecordedLaunchctl(true, true)
		XCTAssertFalse(remove(foreign))
		XCTAssertEqual(foreign.calls, [])
		try install()
		let held = RecordedLaunchctl(true, false)
		XCTAssertFalse(remove(held), "it would not leave")
		XCTAssertEqual(held.calls, [["print", target], ["bootout", target]])
		XCTAssertEqual(FileManager.default.contents(atPath: plist), installed)
		let changed = RecordedLaunchctl(true, true)
		changed.during[1] = { [plist] in try? Data("another".utf8).write(to: URL(fileURLWithPath: plist)) }
		XCTAssertFalse(remove(changed), "replaced while it left")
		XCTAssertTrue(FileManager.default.fileExists(atPath: plist))
		try install()
		let run = RecordedLaunchctl(false)
		XCTAssertTrue(remove(run))
		XCTAssertEqual(run.words, ["print"], "an agent that is not loaded has nothing to leave")
		XCTAssertFalse(FileManager.default.fileExists(atPath: plist))
	}

	func testALinkOrATooLongFileIsNotThisAgent() throws {
		func isOwn(_ answers: Bool...) -> Bool {
			let run = RecordedLaunchctl()
			run.answers = answers
			let own = legacyRemapGuardianIsOwnLoadedAgent(executablePath: executable, runner: run, homeDirectory: fixture.home.path)
			XCTAssertEqual(run.calls, answers.isEmpty ? [] : [["print", target]])
			return own
		}
		XCTAssertFalse(isOwn(), "no file")
		try install()
		XCTAssertTrue(isOwn(true))
		XCTAssertFalse(isOwn(false))
		try install(installed + Data(repeating: 32, count: 20_000))
		XCTAssertFalse(isOwn())
		let real = fixture.home.path + "/real.plist"
		try installed.write(to: URL(fileURLWithPath: real))
		try FileManager.default.removeItem(atPath: plist)
		XCTAssertEqual(symlink(real, plist), 0)
		XCTAssertFalse(isOwn())
	}

	func testAGuardianIsWellOnlyWhileItHoldsItsLockAndSaysItIsActive() throws {
		let filesBefore = steadyOpenFileCount()
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths), "never started")
		try fixture.startGuardian()
		XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths))
		XCTAssertTrue(waitForLegacyGuardianHealth(fixture.paths))
		try fixture.publish(.draining)
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
		try fixture.publish(inode: 1)
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
		try fixture.publish()
		fixture.stopGuardian()
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
		XCTAssertEqual(unlink(fixture.paths.activationGate), 0)
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths), "no gate")
		assertOpenFiles(comeBackTo: filesBefore, "every file is closed")
	}

	func testAGuardianThatStartsLateIsWaitedFor() throws {
		let late = DispatchSemaphore(value: 0)
		DispatchQueue.global().async {
			usleep(LauncherTimings.testGuardianSettle.microseconds)
			try? self.fixture.startGuardian()
			late.signal()
		}
		XCTAssertTrue(waitForLegacyGuardianHealth(fixture.paths))
		late.wait()
	}

	func testTheRunnerReportsTheExactEndOfItsProgram() throws {
		let filesBefore = steadyOpenFileCount()
		func status(_ script: String, timeout: TimeInterval = 20) -> Int32? {
			PosixGuardianLaunchctlRunner(program: "/bin/sh", timeout: timeout).exitStatus(arguments: ["-c", script])
		}
		XCTAssertEqual(status("exit 0"), 0)
		XCTAssertEqual(status("exit 113"), 113)
		XCTAssertEqual(status("exit 255"), 255)
		XCTAssertNil(status("kill -9 $$"), "ended by a signal")
		XCTAssertNil(PosixGuardianLaunchctlRunner(program: "/absent/program").exitStatus(arguments: []))
		XCTAssertTrue(PosixGuardianLaunchctlRunner(program: "/bin/sh").run(arguments: ["-c", "exit 0"]))
		XCTAssertFalse(PosixGuardianLaunchctlRunner(program: "/bin/sh").run(arguments: ["-c", "exit 1"]))
		XCTAssertEqual(status("cat; echo unread; echo unread >&2"), 0, "nothing to read, and nobody listens")
		assertOpenFiles(comeBackTo: filesBefore, "every file is closed")
	}

	func testAProgramThatHangsIsEndedHoweverItResists() throws {
		let marker = fixture.home.path + "/asked"
		let start = Date()
		let run = PosixGuardianLaunchctlRunner(program: "/bin/sh", timeout: 0.1)
		XCTAssertNil(run.exitStatus(arguments: ["-c", "trap ': > \"$0\"; exit 0' TERM; while :; do sleep 0.02; done", marker]))
		XCTAssertTrue(FileManager.default.fileExists(atPath: marker), "it is asked to leave first")
		XCTAssertNil(run.exitStatus(arguments: ["-c", "trap '' TERM; while :; do sleep 0.02; done"]), "then ended")
		XCTAssertLessThan(Date().timeIntervalSince(start), 10)
		var status: Int32 = 0
		XCTAssertEqual(waitpid(-1, &status, WNOHANG), -1, "no child is left")
	}
}
