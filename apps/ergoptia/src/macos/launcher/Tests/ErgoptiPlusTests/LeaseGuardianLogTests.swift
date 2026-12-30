// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianLogTests.swift

// ==============================================================================
// MODULE: Lease Guardian Log Tests
// DESCRIPTION:
// launcher.log is all a user can send about a guardian that did not answer or
// that revoked their remapping: each of those decisions leaves its line, and a
// retry that fails again and again does not fill the file.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianLogTests: XCTestCase {
	private let log = "Library/Logs"
	private var fixture: LeaseGuardianFixture!
	private var fences = RecordedFences()
	private var token = ""
	private var owners: [Int32] = []

	override func setUpWithError() throws {
		try XCTSkipIf(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
			"the guardian writes no line under this test runner")
		fixture = try LeaseGuardianFixture()
		token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
	}
	override func tearDownWithError() throws {
		owners.forEach { Darwin.close($0) }
		if let fixture {
			_ = chmod(fixture.paths.records, 0o700)
			try fixture.removeOnceIdle()
		}
	}

	/// How many lines of this log hold these words.
	private func lines(_ words: String, in path: String = LauncherLog.filePath) -> Int {
		let text = FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } ?? ""
		return text.split(separator: "\n").filter { $0.contains(words) }.count
	}
	private func guardian(cap: Int = 64, answers: Bool = true,
		locker: @escaping (Int32) -> LeaseGuardianGateLockResult = lockGuardianActivationGate,
		ended: DispatchSemaphore? = nil) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/absent/shared", ownedCLIPath: "/absent/owned",
			acknowledgementWriter: { answers && writeGuardianFileAtomically(data: $0, path: $1, directory: $2) },
			maximumUnacknowledgedRecords: cap, terminateProcess: { _ in ended?.signal() }, activationGateLocker: locker,
			activationGateRetrySleep: { _ in }, generation: fixture.generation)
	}

	func testARepeatedLineIsWrittenOncePerInterval() {
		let key = token, words = "repeated " + token
		RemapGuardianLog.write(key: key, message: words)
		RemapGuardianLog.write(key: key, message: words)
		XCTAssertEqual(lines("remap guardian: " + words), 1)
		RemapGuardianLog.write(key: key, message: words, minimumInterval: 0)
		XCTAssertEqual(lines(words), 2)
		usleep(LauncherTimings.testGuardianSettle.microseconds)
		RemapGuardianLog.write(key: key, message: words, minimumInterval: 0.1)
		XCTAssertEqual(lines(words), 3, "the interval is over")
		RemapGuardianLog.write(key: key + "2", message: words)
		XCTAssertEqual(lines(words), 4, "another cause is another line")
	}

	func testEachDecisionAboutASessionNamesIt() throws {
		let record = fixture.record(token)
		owners.append(try fixture.own(record))
		let silent = guardian(answers: false)
		XCTAssertTrue(silent.processRecordsOnceForTesting())
		XCTAssertEqual(lines("durable ARMED acknowledgement failed token=" + token), 1)
		Darwin.close(owners.removeLast())
		LeaseGuardianFixture.until("revoked and said") { self.lines("exact token fenced twice token=" + self.token) == 1 }
		XCTAssertEqual(lines("abandoned exact token detected; fencing token=" + token), 1)
	}

	func testARecordOverTheLimitIsNamed() throws {
		owners.append(try fixture.own(fixture.record(token)))
		// Said once in ten seconds for all sessions: another test of this process may just have said it.
		let deadline = Date(timeIntervalSinceNow: 20)
		repeat {
			fixture.waitForNoGuardian()
			let full = guardian(cap: 0)
			XCTAssertTrue(full.processRecordsOnceForTesting())
			if lines("unacknowledged record cap reached; refusing token=" + token) > 0 { break }
			usleep(LauncherTimings.testGuardianSettle.microseconds)
		} while Date() < deadline
		XCTAssertEqual(lines("unacknowledged record cap reached; refusing token=" + token), 1)
	}

	func testARecordThatCannotBeOpenedIsNamed() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let path = fixture.paths.recordPath(token: token)
		try XCTUnwrap(fixture.record(token).encoded).write(to: URL(fileURLWithPath: path))
		XCTAssertEqual(chmod(path, 0o400), 0)
		let running = guardian()
		XCTAssertTrue(running.processRecordsOnceForTesting())
		XCTAssertEqual(lines("record open or identity validation failed token=\(token) errno=\(EACCES)"), 1)
	}

	func testAStoppingGuardianSaysWhatBlockedItAndThatItFinished() throws {
		owners.append(try fixture.own(fixture.record(token)))
		var failed = false
		let ended = DispatchSemaphore(value: 0)
		let running = guardian(locker: { gate in
			guard failed else { failed = true; return .failed(EBADF) }
			return lockGuardianActivationGate(gate)
		}, ended: ended)
		XCTAssertTrue(running.processRecordsOnceForTesting())
		running.terminateForTesting()
		XCTAssertEqual(ended.wait(timeout: .now() + 10), .success)
		XCTAssertGreaterThanOrEqual(lines("activation drain gate failed errno=\(EBADF); retrying fail-closed"), 1)
		XCTAssertGreaterThanOrEqual(lines("all published exact tokens fenced before exit"), 1)
	}

	// ===== The launchd role, in its own process and with its own log =====

	#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var home = ""
	private var paths: LeaseGuardianPaths { LeaseGuardianPaths(homeDirectory: home) }
	private var childLog: String { home + "/" + kMacOSLogsHomeRelativePath + "/" + kLauncherLogFileName }

	/// The real guardian, in a private home it also writes its log in.
	private func withGuardianProcess(before: () -> Void = {}, _ body: (LauncherRoleProcess) throws -> Void) throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ergopti-guardian-lifetime-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		XCTAssertEqual(chmod(folder.path, 0o700), 0)
		home = folder.path
		defer {
			_ = chmod(paths.records, 0o700)
			try? FileManager.default.removeItem(at: folder)
		}
		for path in [paths.records, paths.acknowledgements] {
			try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
		}
		before()
		try body(try LauncherRoleProcess([kKarabinerLeaseGuardianLifetimeTestFlag, home], changes: ["HOME": home, "CFFIXED_USER_HOME": home]))
	}
	private func wrote(_ words: String) {
		LeaseGuardianFixture.until("wrote: " + words) { self.lines(words, in: self.childLog) > 0 }
	}
	private func private_(_ path: String) throws {
		try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
	}
	/// Puts a living session into the guardian's folder before or after it starts.
	private func ownInChild() throws -> Int32 {
		let record = fixture.record(token), path = paths.recordPath(token: token)
		let staged = home + "/staged"
		try XCTUnwrap(record.encoded).write(to: URL(fileURLWithPath: staged))
		let owner = try fixture.open(staged)
		XCTAssertEqual(ergoptiFlock(owner, LOCK_EX | LOCK_NB), 0)
		XCTAssertEqual(rename(staged, path), 0)
		return owner
	}
	private func answeredInChild() {
		LeaseGuardianFixture.until("answered") {
			FileManager.default.fileExists(atPath: self.paths.acknowledgementPath(token: self.token))
		}
	}

	func testTheStartedGuardianAnswersTheSessionsAlreadyThere() throws {
		let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ergopti-guardian-lifetime-" + UUID().uuidString)
		home = folder.path
		defer { try? FileManager.default.removeItem(at: folder) }
		for path in [home, paths.records, paths.acknowledgements] {
			try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
		XCTAssertEqual(chmod(home, 0o700), 0)
		let owner = try ownInChild()
		defer { Darwin.close(owner) }
		let started = Date()
		let child = try LauncherRoleProcess([kKarabinerLeaseGuardianLifetimeTestFlag, home], changes: ["HOME": home, "CFFIXED_USER_HOME": home])
		defer { child.end() }
		answeredInChild()
		XCTAssertLessThan(Date().timeIntervalSince(started), 8, "at its start, not at its next round")
		wrote("singleton armed and durable records scanned")
		XCTAssertTrue(replaceGuardianData(try XCTUnwrap(fixture.record(token, state: .retired).encoded), descriptor: owner))
		XCTAssertEqual(unlink(paths.recordPath(token: token)), 0)
		XCTAssertEqual(ergoptiFlock(owner, LOCK_UN), 0)
		LeaseGuardianFixture.until("its answer is gone") {
			!FileManager.default.fileExists(atPath: self.paths.acknowledgementPath(token: self.token))
		}
		// A guardian that answered a session listens already: a stop asked now is never lost.
		XCTAssertEqual(kill(child.process, SIGTERM), 0)
		XCTAssertEqual(child.exit(), LeaseWorkerExit.success.rawValue)
		wrote("SIGTERM received; fencing every published exact token")
	}

	/// launchd may ask a guardian to stop at the very moment it has started: it then drains or simply ends, but it
	/// never stays. Each round asks as soon as the guardian says it is there, just before it listens.
	func testAStopAskedAsTheGuardianStartsIsNeverLost() throws {
		for round in 1...20 {
			try withGuardianProcess { child in
				defer { child.end() }
				LeaseGuardianFixture.until("it is there") {
					let said = FileManager.default.contents(atPath: self.paths.singletonLock) ?? Data()
					return String(decoding: said, as: UTF8.self).contains(LeaseGuardianSingletonState.active.rawValue)
				}
				XCTAssertEqual(kill(child.process, SIGTERM), 0)
				guard let end = child.exit() else { return XCTFail("the request of round \(round) was lost") }
				XCTAssertTrue([LeaseWorkerExit.success.rawValue, -SIGTERM].contains(end), "\(end)")
			}
		}
	}

	func testAGuardianThatCannotStartSaysWhy() throws {
		try withGuardianProcess { first in
			defer { first.end() }
			wrote("singleton armed and durable records scanned")
			let second = try LauncherRoleProcess([kKarabinerLeaseGuardianLifetimeTestFlag, home],
				changes: ["HOME": home, "CFFIXED_USER_HOME": home])
			XCTAssertEqual(second.exit(), LeaseWorkerExit.guardianUnavailable.rawValue)
			wrote("exclusive singleton acquisition failed (errno=")
			first.end()
			try FileManager.default.removeItem(atPath: paths.records)
			try Data().write(to: URL(fileURLWithPath: paths.records))
			let third = try LauncherRoleProcess([kKarabinerLeaseGuardianLifetimeTestFlag, home],
				changes: ["HOME": home, "CFFIXED_USER_HOME": home])
			XCTAssertEqual(third.exit(), LeaseWorkerExit.guardianUnavailable.rawValue)
			wrote("secure directory preparation failed")
		}
	}

	/// The number tells a file the user must repair from a limit of the machine.
	func testAGuardianThatCannotOpenItsFilesNamesTheErrorOfTheSystem() throws {
		for file in ["guardian.lock", "activation.lock"] {
			try withGuardianProcess(before: {
				XCTAssertEqual(symlink("/dev/null", self.paths.root + "/" + file), 0)
			}, { child in
				XCTAssertEqual(child.exit(), LeaseWorkerExit.guardianUnavailable.rawValue, file)
				wrote("exclusive singleton acquisition failed (errno=\(ELOOP))")
			})
		}
	}

	func testAGuardianWhoseRecordsFolderIsReplacedSaysSo() throws {
		try withGuardianProcess { child in
			wrote("singleton armed and durable records scanned")
			try FileManager.default.moveItem(atPath: paths.records, toPath: home + "/moved")
			XCTAssertEqual(child.exit(), LeaseWorkerExit.success.rawValue)
			wrote("records directory inode changed; draining exact leases")
			wrote("records directory identity was invalidated; fencing every published exact token")
		}
	}

	func testAGuardianWhoseParentFolderIsReplacedSaysSo() throws {
		try withGuardianProcess { child in
			wrote("singleton armed and durable records scanned")
			let moved = home + "/moved"
			try FileManager.default.moveItem(atPath: paths.root, toPath: moved)
			try private_(paths.records)
			try Data().write(to: URL(fileURLWithPath: moved + "/records/note"))
			XCTAssertEqual(child.exit(), LeaseWorkerExit.success.rawValue)
			wrote("records directory path no longer names the watched inode; fencing every published exact token")
		}
	}

	func testAGuardianThatCannotListItsRecordsSaysSo() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		try withGuardianProcess { child in
			wrote("singleton armed and durable records scanned")
			XCTAssertEqual(chmod(paths.records, 0o300), 0)
			try Data().write(to: URL(fileURLWithPath: paths.records + "/note"))
			XCTAssertEqual(child.exit(), LeaseWorkerExit.success.rawValue)
			wrote("records directory scan failed; fencing every published exact token")
			XCTAssertEqual(lines("records directory scan failed", in: childLog), 2, "the failure itself, then what it leads to")
		}
	}

	/// The revocations of this one reach the tool installed on the machine, so it runs only where there is none.
	func testAGuardianWhoseWatchedRecordIsReplacedNamesIt() throws {
		try XCTSkipIf([kCanonicalKarabinerCLIPath, kOwnedKarabinerCLIPath].contains { FileManager.default.isExecutableFile(atPath: $0) },
			"a remapper is installed here")
		try withGuardianProcess { child in
			defer { child.end() }
			let owner = try ownInChild()
			defer { Darwin.close(owner) }
			answeredInChild()
			try XCTUnwrap(fixture.record(token).encoded)
				.write(to: URL(fileURLWithPath: paths.recordPath(token: token)), options: .atomic)
			wrote("live record path identity changed token=" + token + "; fencing every published exact token")
		}
	}
	#endif
}
