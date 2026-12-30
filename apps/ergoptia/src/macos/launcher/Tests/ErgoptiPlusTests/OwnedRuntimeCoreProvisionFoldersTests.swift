// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreProvisionFoldersTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Provision Folders Tests
// DESCRIPTION:
// The helper makes the Core's data folders with the administrator's rights: it
// looks at them and at its own rights around each one, and closes what it opened
// whatever the system refuses. While it works, every other question waits.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreProvisionFoldersTests: XCTestCase {
	private typealias Scene = OwnedRuntimeProvisionScene
	private typealias Provision = OwnedRuntimeCoreProvisionOwner
	private var scene: Scene!
	private var support: URL { scene.fixture.support }
	private var data: URL { support.appendingPathComponent("RemapRuntime") }

	/// Launchd refuses the Core's job, so a start that reaches it ends there.
	override func setUpWithError() throws {
		scene = try Scene()
		scene.fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
	}
	override func tearDownWithError() throws { try scene?.remove(); scene = nil }

	/// The data folders made so far, or nil before the first.
	private func made() -> [String]? { try? scene.fixture.contents(data) }
	private var reachedLaunchd: Bool { scene.fixture.asked.contains { $0.hasPrefix("bootstrap") } }
	private func start() -> OwnedRuntimeInstallFailure? {
		guard let owner = scene.owner else { XCTFail("no owner"); return nil }
		do { try offMainThread { _ = try owner.provisionAndStartCore() } } catch { return error as? OwnedRuntimeInstallFailure }
		return nil
	}

	// ==========================
	// ===== 1.1) The looks =====
	// ==========================

	func testTheRightsAreAskedBeforeAndAfterEachFolder() {
		var states: [[String]] = []
		scene.watch { _ in if let made = self.made(), !self.reachedLaunchd { states.append(made) } }
		XCTAssertEqual(start(), .cleanupPending)
		// The last two are the start's own: it asks once more, and so does its service file.
		XCTAssertEqual(states, [[], [], ["config"], ["config"], ["config", "tmp"], ["config", "tmp"]]
			+ Array(repeating: ["config", "log", "tmp"], count: 3))
	}

	func testTheRightsAreAskedBeforeTheFirstFolder() {
		var written = 0
		scene.watch { _ in
			guard self.made() == nil, self.scene.disk() == "none, whole 644" else { return }
			written += 1
			if written == 2 { self.scene.fixture.users = (0, 501) }
		}
		XCTAssertEqual(start(), .principal)
		XCTAssertEqual(written, 2, "once for the service file, once for the folder")
		XCTAssertNil(made())
	}

	func testAFolderOpenedToOthersMeanwhileStopsTheStart() {
		scene.watch { _ in if self.made() == [] { XCTAssertEqual(chmod(self.data.path, 0o775), 0) } }
		XCTAssertNotNil(start())
		XCTAssertFalse(reachedLaunchd)
	}

	func testAFolderExchangedMeanwhileReceivesNothing() throws {
		let former = support.appendingPathComponent("Former")
		scene.watch { _ in
			guard self.made() == [], !FileManager.default.fileExists(atPath: former.path) else { return }
			XCTAssertEqual(Darwin.rename(self.data.path, former.path), 0)
			XCTAssertEqual(Darwin.mkdir(self.data.path, 0o755), 0)
		}
		XCTAssertEqual(start(), .mutated)
		XCTAssertEqual(try scene.fixture.contents(former), [])
		XCTAssertEqual(made(), [])
		XCTAssertFalse(reachedLaunchd)
	}

	// ================================
	// ===== 1.2) The descriptors =====
	// ================================

	/// A number is taken away after the last look at the folders: what could not be closed is a debt.
	func testAFolderThatCouldNotBeClosedStopsTheStart() throws {
		for name in ["support", "data"] {
			try scene.remove(); scene = try Scene()
			scene.fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
			var early: [Int32] = [], closed: Int32?
			scene.watch { _ in
				guard let made = self.made() else { early = descriptorNumbers(of: self.support); return }
				guard made.count == 3, closed == nil else { return }
				// The folder's own tree holds the number just below its duplicate, or the last one taken.
				let number = name == "support" ? early.dropLast().last : descriptorNumbers(of: self.data).last
				closed = number
				XCTAssertEqual(number.map { Darwin.close($0) }, 0, name)
			}
			XCTAssertEqual(start(), .cleanupPending, name)
			XCTAssertNotNil(closed, name)
			XCTAssertFalse(reachedLaunchd, name)
		}
	}

	func testAFolderNumberedZeroIsHeldAndClosed() throws {
		// The service file asks first, before the folders are opened at all.
		for (folder, moment) in [(nil, 2), ([], 1)] as [([String]?, Int)] {
			try scene.remove(); scene = try Scene()
			scene.fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
			XCTAssertTrue(withStandardInputToTake {
				var questions = 0
				scene.watch { _ in
					guard self.made() == folder, self.scene.disk() == "none, whole 644" else { return }
					questions += 1
					if questions == moment { Darwin.close(STDIN_FILENO) }
				}
				XCTAssertEqual(start(), .cleanupPending)
				XCTAssertGreaterThanOrEqual(questions, moment)
				XCTAssertTrue(reachedLaunchd)
			}, "\(String(describing: folder))")
			XCTAssertEqual(made(), ["config", "log", "tmp"])
		}
	}

	/// A folder that was made but could not be opened stays closed to everyone else.
	func testAFolderMadeForWantOfFilesIsPrivate() throws {
		var left: Set<mode_t> = [], done = false
		for count in 0..<200 where !done {
			let parent = support.appendingPathComponent("Budget \(count)"), before = steadyOpenFileCount()
			try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
			var failure: Error?
			try withFilesLeft(count) { do { try Provision.fixturePrepareDirectories(parent: parent); done = true } catch { failure = error } }
			XCTAssertEqual(openFileCount(), before, "\(count) files left")
			let root = parent.appendingPathComponent("RemapRuntime")
			for path in [root.path] + ["config", "tmp", "log"].map({ root.path + "/" + $0 }) {
				var value = stat()
				guard lstat(path, &value) == 0, value.st_mode & 0o7777 != 0o755 else { continue }
				left.insert(value.st_mode & 0o7777)
				XCTAssertEqual(failure as? OwnedRuntimeInstallFailure, .protection, "\(count) files left")
			}
		}
		XCTAssertTrue(done)
		XCTAssertEqual(left, [0o700])
	}

	func testAnIdentityOrALockThatCouldNotBeClosedIsNotGivenBack() throws {
		for index in 0..<2 {
			let fixture = try OwnedRuntimeHelperFixture()
			defer { XCTAssertNoThrow(try fixture.remove()) }
			try fixture.writeInstalled()
			let identities = OwnedRuntimeTakenIdentities(fixture), site = fixture.site
			let owner = try XCTUnwrap(try offMainThread { Provision.acquire(site) })
			func part(_ name: String, of object: Any) throws -> Any { try XCTUnwrap(Mirror(reflecting: object).children.first { $0.label == name }?.value) }
			let lifecycle = try part("lifecycle", of: owner), image = Mirror(reflecting: try part("admissionTree", of: lifecycle)).children.first?.value
			// The lock's image is no longer looked at once the lock's identity was asked for the last time.
			var questions = 0, last = 0
			identities.asked = { if $0 == index { questions += 1 } }
			XCTAssertNoThrow(try owner.verifyForPlistCustody())
			last = questions; questions = 0
			let ancestors = try XCTUnwrap(try part("ancestors", of: try XCTUnwrap(image)) as? [Int32])
			identities.asked = { if $0 == 0 { questions += 1; if index == 0 && questions == last { XCTAssertEqual(Darwin.close(ancestors.last!), 0) } } }
			if index == 1 {
				let number = try heldDescriptor("descriptor", of: try part("publisher", of: owner))
				identities.asked = { if $0 == 0 { questions += 1; if questions == 1 { XCTAssertEqual(Darwin.close(number), 0) } } }
			}
			XCTAssertFalse(owner.retireUntouchedObservations(), "\(index)")
			// Only this test may give back what the refused lock still holds.
			if index == 0 { XCTAssertEqual(Darwin.close(try heldDescriptor("descriptor", of: lifecycle)), 0) }
		}
	}

	// ==============================
	// ===== 1.3) One at a time =====
	// ==============================

	func testEveryQuestionWaitsForTheEndOfAStart() throws {
		let owner = try XCTUnwrap(scene.owner), inside = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
		scene.fixture.instead = {
			guard $0[0] == "bootstrap" else { return nil }
			inside.signal(); go.wait()
			return .init(status: 5, bytes: Data())
		}
		let started = DispatchGroup()
		started.enter()
		Thread.detachNewThread { _ = try? owner.provisionAndStartCore(); started.leave() }
		inside.wait()
		let calls: [(String, () -> Void)] = [
			("holds its service file", { _ = owner.holdsPlistCustody() }), ("touched the service", { _ = owner.touchedService() }),
			("gives back untouched", { _ = owner.retireUntouchedObservations() }), ("lends its lock", { try? owner.withCoreNamespace { _ in } }),
			("gives back committed", { _ = owner.retireCommittedObservations() }), ("removes its file", { _ = owner.rollbackUnregisteredPlist() }),
		]
		let answers = calls.map { name, call -> (String, DispatchSemaphore) in
			let answered = DispatchSemaphore(value: 0)
			Thread.detachNewThread { call(); answered.signal() }
			return (name, answered)
		}
		usleep(LauncherTimings.testLateRelaunchSettle.microseconds)
		for (name, answered) in answers { XCTAssertEqual(answered.wait(timeout: .now()), .timedOut, name) }
		go.signal()
		for (name, answered) in answers { XCTAssertEqual(answered.wait(timeout: .now() + 10), .success, name) }
		started.wait()
	}
}
#endif
