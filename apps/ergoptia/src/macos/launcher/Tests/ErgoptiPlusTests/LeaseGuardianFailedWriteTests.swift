// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianFailedWriteTests.swift

// ==============================================================================
// MODULE: Lease Guardian Failed Write Tests
// DESCRIPTION:
// A disk that takes no byte, or a folder that takes no file: a session does not
// arm, a guardian does not start or does not look alive, nothing half written is
// left, and nothing of another session is removed. The file size limit of this
// process stands for the full disk.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LeaseGuardianFailedWriteTests: XCTestCase {
	private var fixture: LeaseGuardianFixture!
	private let fences = RecordedFences()
	private var limit = rlimit()
	private var previousHandler: (@convention(c) (Int32) -> Void)?

	override func setUpWithError() throws {
		fixture = try LeaseGuardianFixture()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &limit), 0)
		previousHandler = Darwin.signal(SIGXFSZ, SIG_IGN)
	}
	override func tearDownWithError() throws {
		emptyTheDisk()
		_ = Darwin.signal(SIGXFSZ, previousHandler)
		for folder in [fixture.home.path, fixture.paths.root] { _ = chmod(folder, 0o700) }
		try fixture.removeOnceIdle()
	}

	/// Every write to a file fails from here, until the disk is emptied.
	private func fillTheDisk() {
		var none = limit
		none.rlim_cur = 0
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &none), 0)
	}
	private func emptyTheDisk() { XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &limit), 0) }
	private func guardian(locker: @escaping (Int32) -> LeaseGuardianGateLockResult = lockGuardianActivationGate,
		ended: @escaping (Int32) -> Void = { _ in }) -> RemapLeaseGuardianRuntime {
		RemapLeaseGuardianRuntime(paths: fixture.paths, executor: fences, cliPath: "/bin/ls", ownedCLIPath: "/bin/sh",
			terminateProcess: ended, activationGateLocker: locker, generation: fixture.generation)
	}
	private func isFree(_ lock: String) throws -> Bool {
		let descriptor = try fixture.open(lock)
		defer { Darwin.close(descriptor) }
		return ergoptiFlock(descriptor, LOCK_SH | LOCK_NB) == 0
	}
	private func names(_ folder: String) throws -> [String] {
		try FileManager.default.contentsOfDirectory(atPath: folder).sorted()
	}

	func testASessionThatCannotWriteItsRecordDoesNotArm() throws {
		let files = steadyOpenFileCount()
		let registration = fixture.registration(timeout: 0.05)
		fillTheDisk()
		let armed = registration.arm()
		emptyTheDisk()
		XCTAssertFalse(armed)
		XCTAssertEqual(registration.childCloseDescriptors, [])
		XCTAssertEqual(try names(fixture.paths.records), [], "no record and no temporary name")
		assertOpenFiles(comeBackTo: files, "every file is closed")
	}

	func testAFailedSessionNeverRemovesTheRecordOfAnother() throws {
		let path = fixture.paths.recordPath(token: fixture.token)
		try Data("another session".utf8).write(to: URL(fileURLWithPath: path))
		let registration = fixture.registration(timeout: 0.05)
		fillTheDisk()
		let armed = registration.arm()
		emptyTheDisk()
		XCTAssertFalse(armed)
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data("another session".utf8))
	}

	func testAGuardianThatCannotSayItIsActiveDoesNotStart() throws {
		let running = guardian()
		fillTheDisk()
		let started = running.processRecordsOnceForTesting()
		emptyTheDisk()
		XCTAssertFalse(started)
		XCTAssertTrue(try isFree(fixture.paths.singletonLock), "it holds no lock it could be taken for")
		XCTAssertFalse(legacyGuardianIsHealthy(fixture.paths))
	}

	func testAStoppingGuardianThatCannotSayItLetsItsLockGo() throws {
		let owner = try fixture.own(fixture.record())
		defer { Darwin.close(owner) }
		let done = DispatchSemaphore(value: 0)
		var statuses: [Int32] = [], free = false
		let running = guardian(locker: { gate in
			let taken = lockGuardianActivationGate(gate)
			self.fillTheDisk()
			return taken
		}, ended: { status in
			self.emptyTheDisk()
			free = (try? self.isFree(self.fixture.paths.singletonLock)) ?? false
			statuses.append(status)
			done.signal()
		})
		XCTAssertTrue(running.processRecordsOnceForTesting())
		running.terminateForTesting()
		XCTAssertEqual(done.wait(timeout: .now() + 10), .success)
		XCTAssertTrue(free, "a lock still held would let its old state pass for a living guardian")
		XCTAssertEqual(statuses, [LeaseWorkerExit.success.rawValue])
		XCTAssertEqual(fences.calls.map(\.payload), [fixture.fence(), fixture.fence()])
	}

	func testAFileThatCannotBeWrittenWholeReplacesNothing() throws {
		let folder = fixture.paths.records, path = folder + "/answer"
		try Data("before".utf8).write(to: URL(fileURLWithPath: path))
		fillTheDisk()
		let written = writeGuardianFileAtomically(data: Data("after".utf8), path: path, directory: folder)
		emptyTheDisk()
		XCTAssertFalse(written)
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data("before".utf8))
		XCTAssertEqual(try names(folder), ["answer"], "no temporary file is left")
	}

	func testAFileThatCannotBeMovedInPlaceLeavesNothing() throws {
		let folder = fixture.paths.records, path = folder + "/taken"
		try FileManager.default.createDirectory(atPath: path + "/inside", withIntermediateDirectories: true)
		var synced = 0
		XCTAssertFalse(writeGuardianFileAtomically(data: Data("x".utf8), path: path, directory: folder) { _ in synced += 1; return true })
		XCTAssertEqual(synced, 0)
		XCTAssertEqual(try names(folder), ["taken"], "no temporary file is left")
	}

	func testAFileIsPreparedInsideItsOwnFolder() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let folder = fixture.paths.records, path = folder + "/answer"
		XCTAssertEqual(chmod(fixture.paths.root, 0o500), 0)
		XCTAssertTrue(writeGuardianFileAtomically(data: Data("x".utf8), path: path, directory: folder), "nothing is needed beside it")
		XCTAssertEqual(chmod(folder, 0o500), 0)
		defer { _ = chmod(folder, 0o700) }
		XCTAssertFalse(writeGuardianFileAtomically(data: Data("y".utf8), path: path, directory: folder))
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data("x".utf8))
	}

	func testAWriteThatIsNotDurableIsTakenBackOnlyWhileItIsStillItsOwn() throws {
		try XCTSkipIf(geteuid() == 0, "file permissions do not bind the superuser")
		let folder = fixture.paths.records, path = folder + "/answer"
		func write(_ first: @escaping () -> Void) -> Int {
			var synced = 0
			XCTAssertFalse(writeGuardianFileAtomically(data: Data("mine".utf8), path: path, directory: folder) { _ in
				synced += 1
				if synced == 1 { first() }
				return false
			})
			return synced
		}
		XCTAssertEqual(write {}, 2, "removed, and the removal is made durable too")
		XCTAssertEqual(try names(folder), [])
		XCTAssertEqual(write { try? Data("newer".utf8).write(to: URL(fileURLWithPath: path), options: .atomic) }, 1)
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data("newer".utf8), "the file of another writer stays")
		defer { _ = chmod(folder, 0o700) }
		XCTAssertEqual(write { _ = chmod(folder, 0o500) }, 1, "nothing was removed, so nothing is to be made durable")
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data("mine".utf8))
	}

	func testARecordIsReplacedWholeOrNotAtAll() throws {
		let path = fixture.paths.records + "/record", writer = try fixture.open(path)
		defer { Darwin.close(writer) }
		XCTAssertTrue(replaceGuardianData(Data("a longer text".utf8), descriptor: writer))
		XCTAssertTrue(replaceGuardianData(Data("short".utf8), descriptor: writer))
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data("short".utf8))
		XCTAssertTrue(replaceGuardianData(Data(), descriptor: writer))
		XCTAssertEqual(FileManager.default.contents(atPath: path), Data())
		let reader = Darwin.open(path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(reader) }
		XCTAssertFalse(replaceGuardianData(Data("x".utf8), descriptor: reader))
	}

	func testRecordsCountAsEmptyOnlyWhenTheGuardianCouldSeeThem() throws {
		let paths = fixture.paths
		try FileManager.default.removeItem(atPath: paths.records)
		XCTAssertTrue(remapGuardianLeaseRecordsAreEmpty(paths), "a folder never made holds nothing")
		if geteuid() != 0 {
			XCTAssertEqual(chmod(paths.root, 0o000), 0)
			XCTAssertFalse(remapGuardianLeaseRecordsAreEmpty(paths), "it cannot be looked into")
			XCTAssertEqual(chmod(paths.root, 0o700), 0)
		}
		try FileManager.default.removeItem(atPath: paths.root)
		try Data().write(to: URL(fileURLWithPath: paths.root))
		XCTAssertFalse(remapGuardianLeaseRecordsAreEmpty(paths), "a file where the folder belongs")
		try FileManager.default.removeItem(atPath: paths.root)
		try FileManager.default.createDirectory(atPath: paths.root, withIntermediateDirectories: true)
	}

	// ===== The installed agent =====

	private var agent: String { fixture.home.path + "/Library/LaunchAgents/" + kRemapGuardianPlistName }
	private final class Loaded: GuardianLaunchctlRunning {
		func run(arguments: [String]) -> Bool { true }
	}
	private func isOwn(_ executable: String) -> Bool {
		legacyRemapGuardianIsOwnLoadedAgent(executablePath: executable, runner: Loaded(), homeDirectory: fixture.home.path)
	}
	private func install(_ executable: String) throws {
		try FileManager.default.createDirectory(atPath: (agent as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
		try Data(legacyGuardianPlist(executablePath: executable).utf8).write(to: URL(fileURLWithPath: agent))
	}

	/// The agent file is compared up to 16 KiB: a longer one is never taken for this program's.
	func testTheLongestAgentFileThatIsRecognised() throws {
		let shortest = legacyGuardianPlist(executablePath: "/").utf8.count
		func program(_ size: Int) -> String { "/" + String(repeating: "a", count: size - shortest) }
		for (size, recognised) in [(16_383, true), (16_384, true), (16_385, false)] {
			try install(program(size))
			XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: agent)).count, size)
			XCTAssertEqual(isOwn(program(size)), recognised, "\(size) bytes")
		}
	}

	func testAProgramPathWithMarksReachesLaunchdUnchanged() throws {
		let executable = "/Applications/What? <now> & \"then\" 'x'.app/Contents/MacOS/Launcher"
		let text = Data(legacyGuardianPlist(executablePath: executable).utf8)
		let agent = try XCTUnwrap(try PropertyListSerialization.propertyList(from: text, format: nil) as? [String: Any])
		XCTAssertEqual(agent["ProgramArguments"] as? [String], [executable, kKarabinerLeaseGuardianFlag])
	}

	func testReadingTheAgentKeepsNoFileOpen() throws {
		try install("/a")
		let files = steadyOpenFileCount()
		XCTAssertTrue(isOwn("/a"))
		XCTAssertFalse(isOwn("/b"))
		assertOpenFiles(comeBackTo: files, "every file is closed")
	}

	func testAGuardianNobodyStartedIsNotWaitedForAsWell() {
		XCTAssertFalse(waitForLegacyGuardianHealth(fixture.paths))
	}

	func testARegistrationOfNoProgramIsRefused() {
		XCTAssertEqual(remapGuardianRegistrationOutcome(executablePath: ""),
			RemapGuardianRegistrationOutcome(status: .unavailable, note: nil))
		XCTAssertFalse(ensureRemapGuardianRegistered(executablePath: ""))
	}
}
