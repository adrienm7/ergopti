// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LeaseGuardianFixture.swift

// ==============================================================================
// MODULE: Lease Guardian Fixture
// DESCRIPTION:
// A private home with the guardian's folder, and a guardian played by hand: its
// real locks, its state file and its acknowledgements, so that a test can make
// one of them wrong. The recorder stands for the command line tool.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// Every revocation asked for, in order.
final class RecordedFences: LeaseCLIExecuting, LeaseCLIExecutingWithDescriptorClosure {
	struct Call: Equatable { let endpoint: String, payload: String, closed: Set<Int32> }
	private let lock = NSLock()
	private var recorded: [Call] = []
	var calls: [Call] { lock.lock(); defer { lock.unlock() }; return recorded }

	func execute(cliPath: String, payload: String, timeout: TimeInterval, interruption: () -> LeaseCLIInterruption) -> LeaseCLIResult {
		execute(cliPath: cliPath, payload: payload, timeout: timeout, interruption: interruption, closingDescriptors: [])
	}
	func execute(cliPath: String, payload: String, timeout: TimeInterval, interruption: () -> LeaseCLIInterruption,
		closingDescriptors: [Int32]) -> LeaseCLIResult {
		lock.lock(); defer { lock.unlock() }
		XCTAssertEqual(timeout, kCLITimeoutSeconds)
		recorded.append(Call(endpoint: cliPath, payload: payload, closed: Set(closingDescriptors)))
		return .success
	}
}

final class LeaseGuardianFixture {
	let home: URL, paths: LeaseGuardianPaths
	let token = "00112233445566778899aabbccddeeff"
	let nonce = "ffeeddccbbaa99887766554433221100"
	let generation = "1234567890abcdef1234567890abcdef"
	private(set) var singleton: Int32 = -1, gate: Int32 = -1

	init() throws {
		home = FileManager.default.temporaryDirectory.appendingPathComponent("guardian " + UUID().uuidString)
		paths = LeaseGuardianPaths(homeDirectory: home.path)
		for folder in [paths.root, paths.records, paths.acknowledgements] {
			try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		}
	}
	func remove() throws {
		stopGuardian()
		try FileManager.default.removeItem(at: home)
	}
	/// Removes the home of a test whose guardians are gone: one that still revokes keeps its locks, and would
	/// give them back in the middle of the next test.
	func removeOnceIdle(line: UInt = #line) throws {
		stopGuardian()
		waitForNoGuardian(line: line)
		try FileManager.default.removeItem(at: home)
	}

	// ===== The guardian played by hand =====

	func startGuardian() throws {
		singleton = try open(paths.singletonLock)
		gate = try open(paths.activationGate)
		XCTAssertEqual(ergoptiFlock(singleton, LOCK_EX | LOCK_NB), 0)
		try publish()
	}
	func stopGuardian() {
		for descriptor in [singleton, gate] where descriptor >= 0 { Darwin.close(descriptor) }
		singleton = -1; gate = -1
	}
	/// Writes the guardian's state; the gate it names is the real one, moved by these offsets.
	func publish(_ state: LeaseGuardianSingletonState = .active, generation: String? = nil, device: Int64 = 0, inode: UInt64 = 0) throws {
		var attributes = stat()
		XCTAssertEqual(fstat(gate, &attributes), 0)
		let record = LeaseGuardianSingletonRecord(generation: generation ?? self.generation, state: state,
			activationDevice: Int64(attributes.st_dev) + device, activationInode: UInt64(attributes.st_ino) + inode)
		XCTAssertTrue(replaceGuardianData(try XCTUnwrap(record.encoded), descriptor: singleton))
	}
	/// Waits until the guardian of an earlier step has let its lock go: its last queued work may still hold it,
	/// and one that leaves no longer calls itself active before that. Only for when no other one starts: this
	/// look shares the lock for an instant.
	func waitForNoGuardian(line: UInt = #line) {
		Self.until("the guardian before is gone", line: line) { !lockIsHeld }
	}
	private var lockIsHeld: Bool {
		let lock = Darwin.open(paths.singletonLock, O_RDWR | O_CLOEXEC | O_NOFOLLOW)
		guard lock >= 0 else { return false }
		defer { Darwin.close(lock) }
		guard ergoptiFlock(lock, LOCK_SH | LOCK_NB) == 0 else { return true }
		_ = ergoptiFlock(lock, LOCK_UN)
		return false
	}
	/// Whether nobody holds the gate against the guardian.
	var gateIsFree: Bool {
		guard ergoptiFlock(gate, LOCK_EX | LOCK_NB) == 0 else { return false }
		_ = ergoptiFlock(gate, LOCK_UN)
		return true
	}
	/// Acknowledges the record as soon as it appears, as this answer.
	@discardableResult
	func acknowledgeWhenPublished(_ answer: @escaping (LeaseGuardianRecord) -> Data?) -> DispatchSemaphore {
		let done = DispatchSemaphore(value: 0), paths = self.paths, token = self.token
		DispatchQueue.global(qos: .userInitiated).async {
			defer { done.signal() }
			let deadline = Date(timeIntervalSinceNow: 5)
			while Date() < deadline {
				if let data = Self.contents(paths.recordPath(token: token)), let record = LeaseGuardianRecord.parse(data) {
					try? answer(record)?.write(to: URL(fileURLWithPath: paths.acknowledgementPath(token: token)), options: .atomic)
					return
				}
				usleep(LauncherTimings.testFastPoll.microseconds)
			}
		}
		return done
	}

	// ===== The keyboard session =====

	func registration(timeout: TimeInterval = 5, authorized: @escaping () -> Bool = { true }) -> LeaseGuardianRegistration {
		LeaseGuardianRegistration(identity: LeaseIdentity(cliPath: kOwnedKarabinerCLIPath, token: token, modeName: "ergopti_mode_" + token,
			revokedName: "ergopti_revoked_" + token, initialMode: kLeaseModeActive, heartbeatSeconds: 5), paths: paths,
			armTimeout: timeout, activationAuthorized: authorized)
	}
	func record(_ token: String? = nil, state: LeaseGuardianRecordState = .live, runtime: LeaseRuntime = .shared) -> LeaseGuardianRecord {
		LeaseGuardianRecord(token: token ?? self.token, nonce: nonce, ownerPID: getpid(), state: state, runtime: runtime)
	}
	/// Puts a record on the disk; the returned descriptor holds its owner's lock.
	func own(_ record: LeaseGuardianRecord) throws -> Int32 {
		try XCTUnwrap(record.encoded).write(to: URL(fileURLWithPath: paths.recordPath(token: record.token)))
		let owner = try open(paths.recordPath(token: record.token))
		XCTAssertEqual(ergoptiFlock(owner, LOCK_EX | LOCK_NB), 0)
		return owner
	}
	func acknowledgement(_ token: String? = nil) -> Data? {
		Self.contents(paths.acknowledgementPath(token: token ?? self.token))
	}
	var records: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: paths.records)) ?? ["unreadable"]).sorted() }
	var acknowledgements: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: paths.acknowledgements)) ?? ["unreadable"]).sorted() }
	func fence(_ token: String? = nil) -> String {
		let token = token ?? self.token
		return "{\"ergopti_mode_\(token)\":0,\"ergopti_revoked_\(token)\":1}"
	}

	/// Reads a file once it is there. A refused opening takes a number for an instant, maybe the one another
	/// thread is about to be given: asking for the name first takes none.
	private static func contents(_ path: String) -> Data? {
		access(path, F_OK) == 0 ? FileManager.default.contents(atPath: path) : nil
	}
	func open(_ path: String) throws -> Int32 {
		let descriptor = Darwin.open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
		guard descriptor >= 0 else { throw POSIXError(.EIO) }
		return descriptor
	}
	/// Waits a bounded time for something another thread does.
	static func until(_ name: String, line: UInt = #line, _ reached: () -> Bool) {
		let deadline = Date(timeIntervalSinceNow: 10)
		while !reached() && Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertTrue(reached(), name, line: line)
	}
}

/// On Linux the system opens one file per clock at the first timer that uses it, and keeps it: late, it would take
/// the number a test has just freed. Reading this once opens them all.
private let timerFilesAreOpen: Bool = {
	let soon = LauncherTimings.testFastPoll.microseconds, fired = DispatchGroup()
	let timers = [false, true].map { wall -> DispatchSourceTimer in
		let timer = DispatchSource.makeTimerSource()
		fired.enter()
		timer.setEventHandler { fired.leave() }
		if wall { timer.schedule(wallDeadline: .now() + .microseconds(Int(soon))) } else { timer.schedule(deadline: .now() + .microseconds(Int(soon))) }
		timer.resume()
		return timer
	}
	defer { timers.forEach { $0.cancel() } }
	return fired.wait(timeout: .now() + 10) == .success
}()

extension XCTestCase {
	/// Leaves the number 0 free during `body`, then puts the standard input back. A guardian may close its last file
	/// a little after the body: put back before that, the input would be what it closes, for every later test.
	func withoutInput<Result>(_ body: () throws -> Result) rethrows -> Result {
		XCTAssertTrue(timerFilesAreOpen)
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 100)
		XCTAssertGreaterThanOrEqual(saved, 100)
		Darwin.close(STDIN_FILENO)
		defer {
			var free = 0
			LeaseGuardianFixture.until("the number 0 is given back") {
				free = inputIsFree ? free + 1 : 0
				return free >= 5
			}
			_ = dup2(saved, STDIN_FILENO)
			Darwin.close(saved)
		}
		return try body()
	}
	var inputIsFree: Bool { fcntl(STDIN_FILENO, F_GETFD) == -1 }
	func inputIs(_ path: String) -> Bool {
		var named = stat(), open = stat()
		return lstat(path, &named) == 0 && fstat(STDIN_FILENO, &open) == 0 && named.st_ino == open.st_ino && named.st_dev == open.st_dev
	}
	/// Takes the number 0 with a harmless file, inside `withoutInput`, until the test frees it.
	func holdInput() { XCTAssertEqual(Darwin.open("/dev/null", O_RDONLY | O_CLOEXEC), STDIN_FILENO) }
	func freeInput() { Darwin.close(STDIN_FILENO) }
}
