// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeLifecycleLockTurnsTests.swift

// ==============================================================================
// MODULE: Owned Runtime Lifecycle Lock Turns Tests
// DESCRIPTION:
// The lifecycle lock asked by two threads at once: whoever comes second waits
// until the first one is answered, and nothing is given back under a look that
// is not over. Then what a lock that ended, or owes a close, still answers.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeLifecycleLockTurnsTests: XCTestCase {
	private typealias Lock = OwnedRuntimeServiceLifecycleLock
	private var launcher: OwnedRuntimePublisherFixture!
	private var site = OwnedRuntimeHelperSite(), installation = OwnedRuntimeInstalledPublisher.Installation()
	private var locks: URL { launcher.parent.appendingPathComponent("Locks") }
	/// The questions about the launcher's own signer, by whether the second thread asked them.
	private let count = NSLock()
	private var askedBySecond = 0
	/// Set while the next question about the installed runtime's signer must wait.
	private var pause: (reached: DispatchSemaphore, go: DispatchSemaphore)?

	override func setUpWithError() throws {
		launcher = try OwnedRuntimePublisherFixture()
		let runtime = launcher.parent.appendingPathComponent("Runtime")
		for folder in [locks, runtime] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
		try Data("core".utf8).write(to: runtime.appendingPathComponent("core"))
		XCTAssertTrue(try Lock.fixtureAcquire(parent: locks, exclusive: true, create: true).retire())
		var here = launcher.surroundings(), code: SecStaticCode?
		let signer = launcher.leaf
		here.system.certificate = { [unowned self] _ in
			if Thread.current.name == "second" { count.lock(); askedBySecond += 1; count.unlock() }
			return signer
		}
		site = OwnedRuntimeHelperSite(surroundings: here)
		site.publisher = { try? OwnedRuntimePublisherIdentity.acquireLauncher(in: here).get() }
		site.support = locks; site.protected = false
		XCTAssertEqual(SecStaticCodeCreateWithPath(URL(fileURLWithPath: "/bin/sh") as CFURL, [], &code), errSecSuccess)
		installation.runtime = runtime; installation.protected = false
		installation.code = { [code] _ in code }
		installation.leaf = { [unowned self] _ in
			count.lock(); let waiting = pause; pause = nil; count.unlock()
			if let waiting { waiting.reached.signal(); waiting.go.wait() }
			return signer
		}
		installation.validate = { _, _ in }
	}
	override func tearDownWithError() throws {
		site = .init(); installation = .init()
		try launcher?.remove(); launcher = nil
	}
	private func shared() throws -> Lock {
		try XCTUnwrap(Lock.acquireShared(site, installed: { OwnedRuntimeInstalledPublisher.acquire(self.installation) }))
	}
	private static func inherited(_ held: Lock) -> OwnedRuntimeInstallFailure? {
		var actions: posix_spawn_file_actions_t?
		XCTAssertEqual(posix_spawn_file_actions_init(&actions), 0)
		defer { posix_spawn_file_actions_destroy(&actions) }
		do { try held.installInheritance(actions: &actions); return nil } catch { return error as? OwnedRuntimeInstallFailure }
	}
	/// Calls the lock from a second thread while a first look is held in the middle, then lets the first one go.
	/// - Returns: What the second one had asked or closed by then, and its answer at the end.
	private func whileALookIsUnderWay(_ held: Lock, _ second: @escaping (Lock) -> Bool) -> (askedMeanwhile: Int, closedMeanwhile: Int, answer: Bool) {
		let gate = (reached: DispatchSemaphore(value: 0), go: DispatchSemaphore(value: 0)), over = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
		count.lock(); pause = gate; askedBySecond = 0; count.unlock()
		var answer = false
		Thread.detachNewThread { XCTAssertTrue(held.current(), "the first look finds everything in order"); over.signal() }
		gate.reached.wait()
		let files = steadyOpenFileCount()
		Thread.detachNewThread {
			Thread.current.name = "second"
			started.signal()
			answer = second(held)
			over.signal()
		}
		started.wait()
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		let closed = files - openFileCount()
		count.lock(); let asked = askedBySecond; count.unlock()
		gate.go.signal()
		over.wait(); over.wait()
		return (asked, closed, answer)
	}

	func testALookWaitsForTheOneUnderWay() throws {
		let held = try shared()
		defer { XCTAssertTrue(held.retire()) }
		let questions: [(String, (Lock) -> Bool)] = [
			("current", { $0.current() }), ("an image may start", { $0.permitsInstalledImages() }),
			("a service may be provided", { $0.permitsServiceProvision() }), ("a child inherits it", { Self.inherited($0) == nil }),
		]
		for (name, question) in questions {
			let seen = whileALookIsUnderWay(held, question)
			XCTAssertEqual(seen.askedMeanwhile, 0, "\(name): it asked before its turn")
			XCTAssertTrue(seen.answer, name)
		}
	}

	func testNothingIsGivenBackUnderALook() throws {
		let held = try shared()
		let seen = whileALookIsUnderWay(held) { $0.retire() }
		XCTAssertEqual(seen.closedMeanwhile, 0)
		XCTAssertTrue(seen.answer)
		XCTAssertFalse(held.current())
	}

	/// The lock ended by itself: neither a signer nor a file is to blame.
	func testAnEndedLockSaysSoBeforeAnythingElse() throws {
		let held = try shared()
		XCTAssertNil(Self.inherited(held))
		XCTAssertTrue(held.retire())
		XCTAssertEqual(Self.inherited(held), .cleanupPending)
	}

	/// A close that was refused once is a debt: nothing may start on that lock any more.
	func testALockThatOwesACloseAdmitsNothing() throws {
		let held = try Lock.fixtureAcquire(parent: locks, exclusive: true)
		XCTAssertTrue(held.current())
		XCTAssertTrue(held.fixtureObserveEarlierNativeCloseRefusal())
		XCTAssertFalse(held.current())
		XCTAssertFalse(held.permitsInstalledImages())
		XCTAssertFalse(held.permitsServiceProvision())
		XCTAssertEqual(Self.inherited(held), .cleanupPending)
		let lockFile = Mirror(reflecting: held).children.first { $0.label == "descriptor" }?.value as? Int32
		XCTAssertFalse(held.retire())
		XCTAssertEqual(Darwin.close(try XCTUnwrap(lockFile)), 0, "only this test gives it back")
	}

	private func number(_ held: Lock, _ label: String) throws -> Int32 {
		try XCTUnwrap(Mirror(reflecting: held).children.first { $0.label == label }?.value as? Int32)
	}

	/// The lock's file is named by its volume too: neither its number nor its name may lead to another volume.
	func testTheSameNumberOnAnotherVolumeIsNotTheLock() throws {
		let name = ".runtime-service-lifecycle-lock"
		let held = try Lock.fixtureAcquire(parent: locks, exclusive: true)
		defer { XCTAssertTrue(held.retire()) }
		let made = try OtherVolumeFile.sameNumber(as: locks.path + "/" + name, contents: Data()), folder = made + "-locks"
		XCTAssertEqual(Darwin.mkdir(folder, 0o755), 0)
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(atPath: folder)) }
		XCTAssertEqual(Darwin.rename(made, folder + "/" + name), 0)
		let numbers = [try number(held, "parentDescriptor"), try number(held, "descriptor")]
		let others = [Darwin.open(folder, O_RDONLY | O_DIRECTORY), Darwin.open(folder + "/" + name, O_RDWR)]
		let kept = numbers.map { Darwin.dup($0) }
		defer { (others + kept).forEach { Darwin.close($0) } }
		XCTAssertTrue(held.current())
		XCTAssertEqual(Darwin.dup2(others[0], numbers[0]), numbers[0])
		XCTAssertFalse(held.current(), "its name leads to another volume")
		XCTAssertEqual(Darwin.dup2(others[1], numbers[1]), numbers[1])
		XCTAssertFalse(held.current(), "and so does its number")
		for (file, place) in zip(kept, numbers) { XCTAssertEqual(Darwin.dup2(file, place), place) }
		XCTAssertTrue(held.current())
	}

	/// What the installer writes of a refusal: its cause, then the line that refused.
	private func written(_ work: () throws -> Void) throws -> String {
		let file = locks.deletingLastPathComponent().appendingPathComponent("trail"), errors = Darwin.dup(STDERR_FILENO)
		let trail = Darwin.open(file.path, O_RDWR | O_CREAT | O_TRUNC, 0o600)
		XCTAssertEqual(Darwin.dup2(trail, STDERR_FILENO), STDERR_FILENO)
		OwnedRuntimeInstallTrail.recordsRefusalsForTests = true
		try work()
		OwnedRuntimeInstallTrail.recordsRefusalsForTests = false
		XCTAssertEqual(Darwin.dup2(errors, STDERR_FILENO), STDERR_FILENO)
		[trail, errors].forEach { Darwin.close($0) }
		return try String(contentsOf: file, encoding: .utf8)
	}

	/// A lock that cannot be made is not told as one that cannot be opened: a report names the line.
	func testALockThatCannotBeMadeIsNamedAsThat() throws {
		try XCTSkipIf(getuid() == 0, "a folder's rights do not bind root")
		try FileManager.default.removeItem(atPath: locks.path + "/.runtime-service-lifecycle-lock")
		XCTAssertEqual(Darwin.chmod(locks.path, 0o555), 0)
		defer { XCTAssertEqual(Darwin.chmod(locks.path, 0o755), 0) }
		func refused(create: Bool) throws -> String {
			try written { XCTAssertThrowsError(try Lock.fixtureAcquire(parent: locks, exclusive: true, create: create)) }
		}
		let notMade = try refused(create: true), notOpened = try refused(create: false)
		for told in [notMade, notOpened] { XCTAssertTrue(told.contains("refused-cleanupPending:OwnedRuntimeServiceLifecycleLock.swift:"), told) }
		XCTAssertNotEqual(notMade, notOpened)
	}
}
#endif
