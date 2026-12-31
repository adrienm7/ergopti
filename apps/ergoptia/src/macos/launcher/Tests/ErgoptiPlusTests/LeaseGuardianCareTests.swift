// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianCareTests.swift

// ==============================================================================
// MODULE: Lease Guardian Care Tests
// DESCRIPTION:
// What the guardian does so that nobody else is harmed or misled: it gives every
// lock back while it waits, closes its files to other users, sleeps between two
// looks, keeps the words of launchctl to itself and says each decision again.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// Answers each launchctl command as told.
private final class ToldLaunchctl: GuardianLaunchctlRunning {
	private var answers: [Bool]
	init(_ answers: Bool...) { self.answers = answers }
	func run(arguments: [String]) -> Bool { answers.isEmpty ? false : answers.removeFirst() }
}

final class LeaseGuardianCareTests: XCTestCase {
	private var fixture: LeaseGuardianFixture!
	private let fences = RecordedFences()

	override func setUpWithError() throws { fixture = try LeaseGuardianFixture() }
	override func tearDownWithError() throws { try fixture.removeOnceIdle() }

	private func guardian(probed: @escaping () -> Void = {}, contended: @escaping () -> Void = {}, ended: DispatchSemaphore? = nil) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/absent/shared", ownedCLIPath: "/absent/owned",
			terminateProcess: { _ in ended?.signal() }, singletonProbeObserved: probed, singletonContentionObserved: contended,
			generation: fixture.generation)
	}
	private func armed() throws -> LeaseGuardianRegistration {
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: self.fixture.generation) }
		let session = fixture.registration()
		XCTAssertTrue(session.arm())
		XCTAssertEqual(answered.wait(timeout: .now() + 5), .success)
		return session
	}
	private func ensure(_ run: ToldLaunchctl) -> Bool {
		ensureLegacyRemapGuardianRegistered(executablePath: "/Applications/Launcher", runner: run, homeDirectory: fixture.home.path,
			guardianHealth: { _ in true })
	}
	private func permissions(_ path: String) -> mode_t {
		var attributes = stat()
		XCTAssertEqual(lstat(path, &attributes), 0, path)
		return attributes.st_mode & 0o777
	}
	/// The time and the processor time this thread takes for it, in seconds.
	private func cost(_ body: () -> Void) -> (lasted: Double, used: Double) {
		func used() -> Double {
			var time = timespec()
			XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time), 0)
			return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
		}
		let began = ProcessInfo.processInfo.systemUptime, before = used()
		body()
		return (ProcessInfo.processInfo.systemUptime - began, used() - before)
	}
	private func skipWithoutALog() throws {
		try XCTSkipIf(ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
			"the guardian writes no line under this test runner")
	}
	private func lines(_ words: String) -> Int {
		let text = FileManager.default.contents(atPath: LauncherLog.filePath).map { String(decoding: $0, as: UTF8.self) } ?? ""
		return text.split(separator: "\n").filter { $0.contains(words) }.count
	}

	// ===== Locks and files =====

	func testAGuardianThatWaitsForAProbeLeavesTheLockFreeAndSleeps() throws {
		let probe = try fixture.open(fixture.paths.singletonLock)
		defer { Darwin.close(probe) }
		XCTAssertEqual(ergoptiFlock(probe, LOCK_SH | LOCK_NB), 0)
		var looks: [TimeInterval] = []
		let running = guardian(contended: {
			looks.append(ProcessInfo.processInfo.systemUptime)
			XCTAssertEqual(ergoptiFlock(probe, LOCK_EX | LOCK_NB), 0, "it keeps nothing while it waits")
			XCTAssertEqual(ergoptiFlock(probe, looks.count < 5 ? LOCK_SH : LOCK_UN), 0)
		})
		XCTAssertTrue(running.processRecordsOnceForTesting())
		XCTAssertEqual(looks.count, 5)
		XCTAssertGreaterThanOrEqual((looks.last ?? 0) - (looks.first ?? 0),
			4 * Double(LauncherTimings.guardianSingletonRetry.microseconds) / 1e6)
	}

	/// A child started in the meantime still holds the gate's file: the lock on it must not outlive the session.
	func testAnEndedSessionGivesTheGateBackEvenWhenAChildStillHoldsItsFile() throws {
		try fixture.startGuardian()
		for writes in [true, false] {
			let session = try armed()
			if writes { XCTAssertTrue(session.beginLiveTransport()) }
			let copies = session.childCloseDescriptors.map { fcntl($0, F_DUPFD_CLOEXEC, 100) }
			defer { copies.forEach { Darwin.close($0) } }
			XCTAssertFalse(fixture.gateIsFree)
			session.closePreservingAbandonment()
			XCTAssertTrue(fixture.gateIsFree, writes ? "during a write" : "before the first write")
			XCTAssertEqual(unlink(fixture.paths.recordPath(token: fixture.token)), 0)
		}
	}

	/// The guardian needs that record to revoke the keys: only a session that was revoked may remove it.
	func testASessionThatLetGoNoLongerRemovesItsRecord() throws {
		try fixture.startGuardian()
		let session = try armed()
		session.closePreservingAbandonment()
		session.retireAfterFence()
		XCTAssertEqual(fixture.records, [fixture.token + ".lease"])
		XCTAssertEqual(FileManager.default.contents(atPath: fixture.paths.recordPath(token: fixture.token))
			.flatMap(LeaseGuardianRecord.parse)?.state, .live)
	}

	/// A file left under the private name of a session, by one that died, is not its own to use or to remove.
	func testASessionWhosePrivateFileIsAlreadyThereDoesNotArm() throws {
		let session = fixture.registration(timeout: 0.6), nonce = ManagedLocked<String?>(nil)
		let read = fixture.acknowledgeWhenPublished { record in nonce.change { $0 = record.nonce }; return nil }
		XCTAssertFalse(session.arm())
		XCTAssertEqual(read.wait(timeout: .now() + 10), .success)
		let left = "." + fixture.token + "." + (try XCTUnwrap(nonce.value)) + ".pending"
		XCTAssertTrue(FileManager.default.createFile(atPath: fixture.paths.records + "/" + left, contents: Data("left".utf8)))
		try fixture.startGuardian()
		let answered = fixture.acknowledgeWhenPublished { $0.acknowledgement(guardianGeneration: self.fixture.generation) }
		XCTAssertFalse(session.arm())
		XCTAssertEqual(fixture.records, [left])
		XCTAssertEqual(answered.wait(timeout: .now() + 10), .success)
	}

	func testARoundThatCannotListTheRecordsStopsNobodyWhenNoFolderIsWatched() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let ended = DispatchSemaphore(value: 0)
		let running = guardian(probed: { XCTAssertEqual(chmod(self.fixture.paths.records, 0o300), 0) }, ended: ended)
		XCTAssertTrue(running.processRecordsOnceForTesting())
		XCTAssertEqual(chmod(fixture.paths.records, 0o700), 0)
		XCTAssertEqual(ended.wait(timeout: .now() + .microseconds(Int(LauncherTimings.testGuardianSettle.microseconds))), .timedOut)
		XCTAssertTrue(legacyGuardianIsHealthy(fixture.paths))
	}

	func testTheGuardiansFilesAreClosedToEveryoneElseEvenWhenTheyWereNot() throws {
		let files = [fixture.paths.singletonLock, fixture.paths.activationGate]
		for path in files {
			Darwin.close(try fixture.open(path))
			XCTAssertEqual(chmod(path, 0o666), 0)
		}
		XCTAssertTrue(guardian().processRecordsOnceForTesting())
		for path in files { XCTAssertEqual(permissions(path), 0o600, path) }
	}

	func testTheAgentCanBeReadWhateverMaskTheApplicationHas() {
		let mask = umask(0o400)
		let started = ensure(ToldLaunchctl(false, true, true))
		umask(mask)
		XCTAssertTrue(started)
		XCTAssertEqual(permissions(fixture.home.path + "/Library/LaunchAgents/" + kRemapGuardianPlistName), 0o600)
	}

	/// The two states differ by two letters: a full disk may take the second one only.
	func testAGuardianThatCannotSayItStartsDoesNotStart() throws {
		var limit = rlimit(), short = rlimit(), folder = stat()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &limit), 0)
		Darwin.close(try fixture.open(fixture.paths.activationGate))
		XCTAssertEqual(lstat(fixture.paths.activationGate, &folder), 0)
		let active = LeaseGuardianSingletonRecord(generation: fixture.generation, state: .active,
			activationDevice: Int64(folder.st_dev), activationInode: UInt64(folder.st_ino))
		short = limit
		short.rlim_cur = rlim_t(try XCTUnwrap(active.encoded).count)
		let handler = Darwin.signal(SIGXFSZ, SIG_IGN)
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &short), 0)
		let started = guardian().processRecordsOnceForTesting()
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0)
		_ = Darwin.signal(SIGXFSZ, handler)
		XCTAssertFalse(started)
	}

	func testAFileTakenBackIsTakenBackDurably() {
		let path = fixture.home.path + "/answer"
		var synced = 0
		XCTAssertFalse(writeGuardianFileAtomically(data: Data("mine".utf8), path: path, directory: fixture.home.path) { _ in
			synced += 1
			errno = EIO
			return false
		})
		XCTAssertEqual(synced, 2)
		XCTAssertFalse(FileManager.default.fileExists(atPath: path))
	}

	func testAFileInAFolderThatCannotBeMadeDurableIsTakenBack() {
		let link = fixture.home.path + "/link"
		XCTAssertEqual(symlink(fixture.paths.records, link), 0)
		XCTAssertFalse(writeGuardianFileAtomically(data: Data("mine".utf8), path: link + "/answer", directory: link))
		XCTAssertEqual(fixture.records, [])
	}

	func testTheFirstProcessOfAMachineMayOwnASession() throws {
		let record = LeaseGuardianRecord(token: fixture.token, nonce: fixture.nonce, ownerPID: 1, state: .live)
		XCTAssertEqual(LeaseGuardianRecord.parse(try XCTUnwrap(record.encoded)), record)
	}

	// ===== launchctl =====

	func testAnAgentThatLeavesAtOnceIsNotStarted() {
		XCTAssertFalse(ensure(ToldLaunchctl(false, false, true, false)), "there despite the refusal, then gone")
	}

	func testAnApplicationThatWaitsForItsGuardianSleeps() {
		let wait = cost { XCTAssertFalse(waitForLegacyGuardianHealth(fixture.paths)) }
		XCTAssertLessThan(wait.used, wait.lasted / 4)
	}

	func testWaitingForLaunchctlSleeps() {
		let wait = cost { XCTAssertNil(PosixGuardianLaunchctlRunner(program: "/bin/sleep", timeout: 0.6).exitStatus(arguments: ["30"])) }
		XCTAssertLessThan(wait.used, 0.3)
	}

	func testAChildThatWillNotLeaveHasAQuarterOfASecond() {
		// A child inherits what its parent ignores.
		let former = Darwin.signal(SIGTERM, SIG_IGN)
		let wait = cost { XCTAssertNil(PosixGuardianLaunchctlRunner(program: "/bin/sleep", timeout: 0).exitStatus(arguments: ["30"])) }
		_ = Darwin.signal(SIGTERM, former)
		XCTAssertGreaterThanOrEqual(wait.lasted, 0.25)
		XCTAssertLessThan(wait.lasted, 1.25)
		XCTAssertLessThan(wait.used, 0.12, "it sleeps between two looks")
	}

	func testWhatLaunchctlSaysStaysWithIt() {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		fflush(stdout)
		let saved = [STDOUT_FILENO, STDERR_FILENO].map { fcntl($0, F_DUPFD_CLOEXEC, 100) }
		XCTAssertEqual(dup2(ends[1], STDOUT_FILENO), STDOUT_FILENO)
		XCTAssertEqual(dup2(ends[1], STDERR_FILENO), STDERR_FILENO)
		let status = PosixGuardianLaunchctlRunner(program: "/bin/sh", timeout: 20).exitStatus(arguments: ["-c", "echo word; echo word >&2"])
		XCTAssertEqual(dup2(saved[0], STDOUT_FILENO), STDOUT_FILENO)
		XCTAssertEqual(dup2(saved[1], STDERR_FILENO), STDERR_FILENO)
		saved.forEach { Darwin.close($0) }
		Darwin.close(ends[1])
		var bytes = [UInt8](repeating: 0, count: 64)
		let count = Darwin.read(ends[0], &bytes, bytes.count)
		Darwin.close(ends[0])
		XCTAssertEqual(status, 0)
		XCTAssertEqual(String(decoding: bytes.prefix(max(0, count)), as: UTF8.self), "")
	}

	func testLaunchctlIsStartedWithTheLastFreeFileNumber() throws {
		var limit = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &limit), 0)
		var low = limit
		low.rlim_cur = 200
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &low), 0)
		var fill: [Int32] = []
		while case let next = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC), next >= 0 { fill.append(next) }
		// Another thread may take that one number for an instant, so it is given again.
		var status: Int32?
		for _ in 1...5 where status == nil {
			Darwin.close(fill.removeLast())
			status = PosixGuardianLaunchctlRunner(program: "/bin/sh", timeout: 20).exitStatus(arguments: ["-c", "exit 7"])
			var last: Int32 = -1
			LeaseGuardianFixture.until("the number is taken back") {
				if last < 0 { last = Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC) }
				return last >= 0
			}
			fill.append(last)
		}
		fill.forEach { Darwin.close($0) }
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limit), 0)
		XCTAssertEqual(status, 7)
	}

	/// An agent installed by an earlier version is recognized by its bytes.
	func testTheTextOfTheAgentStaysTheSameFromOneVersionToTheNext() {
		let text = legacyGuardianPlist(executablePath: "/A & \"B\" <c>'s.app/Launcher")
		XCTAssertTrue(text.contains("<string>/A &amp; &quot;B&quot; &lt;c&gt;&apos;s.app/Launcher</string>"))
	}

	func testAProgramThatIsNotThereIsNeverTakenForAnotherChild() {
		let started = fixture.home.path + "/started", leave = fixture.home.path + "/leave"
		let done = DispatchSemaphore(value: 0), status = ManagedLocked<Int32?>(nil)
		Thread.detachNewThread {
			let end = PosixGuardianLaunchctlRunner(program: "/bin/sh", timeout: 20).exitStatus(arguments: ["-c",
				": > \"$0\"; while [ ! -e \"$1\" ]; do sleep 0.02; done; exit 7", started, leave])
			status.change { $0 = end }
			done.signal()
		}
		LeaseGuardianFixture.until("another child runs") { FileManager.default.fileExists(atPath: started) }
		XCTAssertNil(PosixGuardianLaunchctlRunner(program: "/absent/program").exitStatus(arguments: []))
		XCTAssertTrue(FileManager.default.createFile(atPath: leave, contents: nil))
		XCTAssertEqual(done.wait(timeout: .now() + 20), .success)
		XCTAssertEqual(status.value, 7, "its own end is not lost")
	}

	// ===== The log =====

	func testASessionRevokedTwiceWithinASecondIsSaidTwice() throws {
		try skipWithoutALog()
		let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
		for _ in 1...2 {
			Darwin.close(try fixture.own(fixture.record(token)))
			do {
				let running = guardian()
				XCTAssertTrue(running.processRecordsOnceForTesting())
				LeaseGuardianFixture.until("cleaned") { fixture.records.isEmpty }
			}
			fixture.waitForNoGuardian()
		}
		XCTAssertEqual(lines("abandoned exact token detected; fencing token=" + token), 2)
		XCTAssertEqual(lines("exact token fenced twice token=" + token), 2)
	}

	func testAnAnswerThatCannotBeWrittenNamesTheErrorOfTheSystem() throws {
		try skipWithoutALog()
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
		let owner = try fixture.own(fixture.record(token))
		defer { Darwin.close(owner) }
		let running = guardian(probed: { XCTAssertEqual(chmod(self.fixture.paths.acknowledgements, 0o500), 0) })
		XCTAssertTrue(running.processRecordsOnceForTesting())
		XCTAssertEqual(chmod(fixture.paths.acknowledgements, 0o700), 0)
		XCTAssertEqual(lines("durable ARMED acknowledgement failed token=\(token) errno=\(EACCES)"), 1)
	}

	func testAGuardianThatCannotWatchItsFolderNamesTheErrorOfTheSystem() throws {
		try skipWithoutALog()
		let words = "signal or records-directory observation failed (errno=\(ELOOP))", before = lines(words)
		let former = Darwin.signal(SIGTERM, SIG_DFL)
		defer { _ = Darwin.signal(SIGTERM, former) }
		let running = guardian(probed: {
			XCTAssertEqual(rmdir(self.fixture.paths.records), 0)
			XCTAssertEqual(symlink("/dev", self.fixture.paths.records), 0)
		})
		XCTAssertEqual(running.run(), LeaseWorkerExit.guardianUnavailable.rawValue)
		XCTAssertEqual(lines(words), before + 1)
	}

	func testTwoFoldersLostWithinASecondAreBothSaid() throws {
		try skipWithoutALog()
		let words = "records directory inode changed; draining exact leases", before = lines(words)
		for round in 1...2 {
			let ended = DispatchSemaphore(value: 0)
			do {
				let running = guardian(ended: ended)
				XCTAssertTrue(running.startObservingForTesting())
				XCTAssertEqual(rename(fixture.paths.records, fixture.home.path + "/moved \(round)"), 0)
				XCTAssertEqual(ended.wait(timeout: .now() + 10), .success)
			}
			fixture.waitForNoGuardian()
		}
		XCTAssertEqual(lines(words), before + 2)
	}
}
