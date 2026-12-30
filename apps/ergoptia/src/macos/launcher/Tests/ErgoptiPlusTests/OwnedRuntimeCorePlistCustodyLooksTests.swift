// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCorePlistCustodyLooksTests.swift

// ==============================================================================
// MODULE: Owned Runtime Plist Custody Looks Tests
// DESCRIPTION:
// A service file is written and removed with the administrator's rights, so the
// rights, both folders and both files are looked at again around every write.
// Each of them changes at each of these moments: nothing is written after it.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCorePlistCustodyLooksTests: XCTestCase {
	private typealias Scene = OwnedRuntimeProvisionScene
	private typealias Custody = OwnedRuntimeCorePlistCustody
	private var scene: Scene!
	private let loaded = OwnedRuntimeCoreLaunchctl.Observation(status: 0, bytes: Data())

	override func setUpWithError() throws { scene = try Scene() }
	override func tearDownWithError() throws { try scene?.remove(); scene = nil }
	private func renew(_ job: Custody.Job = .core) throws { try scene.remove(); scene = try Scene(job) }

	// ===========================
	// ===== 1.1) The rights =====
	// ===========================

	func testTheRightsAreAskedBeforeAndAfterEveryWriteOfANewFile() throws {
		var custody: Custody?
		XCTAssertEqual(try scene.seen { custody = try scene.open() },
					   ["none, none", "none, none", "empty, none", "pending, none", "pending, none"])
		XCTAssertEqual(try scene.seen { try custody?.prepare() },
					   ["pending, none", "pending, empty 600", "owned, empty 600", "owned, whole 644"])
		XCTAssertEqual(scene.seen { XCTAssertEqual(custody?.current(), true) }, ["owned, whole 644"])
		XCTAssertEqual(scene.seen { XCTAssertEqual(custody?.rollbackUnregistered(), true) },
					   ["owned, whole 644", "owned, whole 644", "owned, none"])
		XCTAssertEqual(scene.disk(), "none, none")
	}

	func testTheRightsAreAskedAroundTheAdoptionOfAFile() throws {
		try scene.writePlist()
		var custody: Custody?
		XCTAssertEqual(try scene.seen { custody = try scene.open(adopt: true) },
					   ["none, whole 644", "none, whole 644", "empty, whole 644", "adopted, whole 644", "adopted, whole 644", "adopted, whole 644"])
		XCTAssertEqual(scene.seen { XCTAssertEqual(custody?.rollbackUnregistered(), true) }, Array(repeating: "adopted, whole 644", count: 3))
		XCTAssertEqual(scene.disk(), "none, whole 644")
	}

	func testTheRightsAreAskedBeforeALedgerAloneIsRemoved() throws {
		let custody = try scene.open()
		XCTAssertEqual(scene.seen { XCTAssertTrue(custody.rollbackUnregistered()) }, ["pending, none", "pending, none"])
		XCTAssertEqual(scene.disk(), "none, none")
	}

	func testTheKeyboardsServiceIsCommittedWithTheRightsToo() throws {
		try renew(.virtualHID)
		var custody: Custody?
		XCTAssertEqual(try scene.seen { custody = try scene.open() }.count, 5)
		try custody?.prepare()
		XCTAssertEqual(scene.seen { XCTAssertEqual(custody?.commitLoaded(loaded), true) }, ["owned, whole 644", "owned, whole 644"])
		XCTAssertEqual(scene.disk(), "none, whole 644")
	}

	/// Opens, writes, then takes back; answers whether each step was done.
	private func wholeLife() -> Bool {
		guard let custody = try? scene.open(), (try? custody.prepare()) != nil else { return false }
		return custody.rollbackUnregistered()
	}
	private func assertNothingIsWritten(after name: String, _ lose: @escaping () -> Void, line: UInt = #line) throws {
		scene.watch()
		XCTAssertTrue(wholeLife(), name, line: line)
		let moments = scene.questions
		XCTAssertGreaterThan(moments, 9, name, line: line)
		for moment in 1...moments {
			try renew()
			var left = "never lost"
			scene.watch { if $0 == moment { lose(); left = self.scene.disk() } }
			XCTAssertFalse(wholeLife(), "\(name) at \(moment)", line: line)
			XCTAssertEqual(scene.disk(), left, "\(name) at \(moment)", line: line)
		}
	}

	func testNothingIsWrittenNorRemovedOnceTheRightsAreGone() throws {
		try assertNothingIsWritten(after: "the rights") { self.scene.fixture.users = (0, 501) }
	}
	func testNothingIsWrittenNorRemovedOnceOthersMayWriteInOneFolder() throws {
		try assertNothingIsWritten(after: "the services' folder") { XCTAssertEqual(chmod(self.scene.fixture.services.path, 0o775), 0) }
		try renew()
		try assertNothingIsWritten(after: "the ledgers' folder") { XCTAssertEqual(chmod(self.scene.ledgers.path, 0o775), 0) }
	}

	func testACustodyEndsWithTheHelperThatTookIt() throws {
		for job in [Custody.Job.core, .virtualHID] {
			try renew(job)
			let custody = try scene.open()
			try custody.prepare()
			XCTAssertTrue(custody.current())
			scene.releaseOwner()
			XCTAssertFalse(custody.current(), job.tag)
			XCTAssertFalse(custody.rollbackUnregistered(), job.tag)
			XCTAssertEqual(scene.disk(), "owned, whole 644", job.tag)
		}
	}

	func testOnlyARepairAdoptsAFile() throws {
		for job in [Custody.Job.core, .virtualHID] {
			try renew(job)
			try scene.writePlist()
			XCTAssertThrowsError(try scene.open(), job.tag) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .destination) }
			XCTAssertEqual(scene.disk(), "none, whole 644", job.tag)
		}
	}

	// ==========================
	// ===== 1.2) The files =====
	// ==========================

	/// The name and the open file agree on a copy that this custody never wrote.
	private func exchange(_ url: URL, heldAs name: String, by custody: Custody, line: UInt = #line) throws {
		let data = try Data(contentsOf: url)
		var value = stat()
		XCTAssertEqual(lstat(url.path, &value), 0, line: line)
		XCTAssertEqual(Darwin.rename(url.path, url.path + "-former"), 0, line: line)
		try data.write(to: url)
		XCTAssertEqual(chmod(url.path, value.st_mode & 0o7777), 0, line: line)
		let other = Darwin.open(url.path, O_RDWR | O_CLOEXEC), held = try heldDescriptor(name, of: custody)
		XCTAssertGreaterThanOrEqual(other, 0, line: line)
		XCTAssertEqual(Darwin.dup2(other, held), held, line: line)
		Darwin.close(other)
	}

	func testAnExactCopyIsNotTheFileOfThisCustody() throws {
		for (name, url) in [("ledger", { self.scene.ledger }), ("file", { self.scene.plist })] as [(String, () -> URL)] {
			try renew()
			let custody = try scene.open()
			try custody.prepare()
			try exchange(url(), heldAs: name, by: custody)
			XCTAssertFalse(custody.current(), name)
			XCTAssertFalse(custody.rollbackUnregistered(), name)
			XCTAssertEqual(scene.disk(), "owned, whole 644", name)
		}
	}

	func testAPreparedFileIsLookedAtAgainWhenAskedTwice() throws {
		let custody = try scene.open()
		try custody.prepare()
		XCTAssertNoThrow(try custody.prepare())
		let file = try FileHandle(forWritingTo: scene.plist)
		try file.write(contentsOf: Data("#".utf8))
		try file.close()
		XCTAssertThrowsError(try custody.prepare()) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .mutated) }
	}

	func testAServiceFileWithoutItsLedgerIsNoLongerHeld() throws {
		let custody = try scene.open()
		try custody.prepare()
		XCTAssertEqual(Darwin.unlink(scene.ledger.path), 0)
		XCTAssertFalse(custody.current())
		XCTAssertFalse(custody.rollbackUnregistered())
		XCTAssertEqual(scene.disk(), "none, whole 644")
	}

	func testAFileChangedRightAfterItsAdoptionIsRefused() throws {
		try scene.writePlist()
		let other = Data(repeating: 0x20, count: try scene.bytes.count)
		scene.watch { _ in
			guard self.scene.disk().hasPrefix("adopted") else { return }
			let file = try FileHandle(forWritingTo: self.scene.plist)
			try file.write(contentsOf: other)
			try file.close()
		}
		XCTAssertThrowsError(try scene.open(adopt: true)) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .mutated) }
		XCTAssertEqual(scene.disk(), "adopted, other 644")
	}

	func testAChangedKeyboardServiceFileIsNotCommitted() throws {
		try renew(.virtualHID)
		let custody = try scene.open()
		try custody.prepare()
		try scene.writePlist(Data("another".utf8))
		XCTAssertFalse(custody.commitLoaded(loaded))
		XCTAssertEqual(scene.disk(), "owned, other 644")
	}

	// =============================
	// ===== 1.3) The Core job =====
	// =============================

	func testTheCoreOfAnotherHelperCommitsNothing() throws {
		let custody = try scene.open()
		try custody.prepare()
		let running = try OwnedRuntimeHelperFixture()
		defer { XCTAssertNoThrow(try running.remove()) }
		try running.writeInstalled()
		try running.startCore()
		let site = running.site
		let core = try XCTUnwrap(try offMainThread { OwnedRuntimeCoreServiceOwner.acquire(site) })
		XCTAssertFalse(custody.commitRegistered(core: core, owner: try XCTUnwrap(scene.owner)))
		XCTAssertEqual(scene.disk(), "owned, whole 644")
		XCTAssertTrue(custody.rollbackUnregistered())
	}

	/// Only a repair takes up a service file that is already there; an install, which does not ask for it, never does.
	func testAnInstallLeavesAnExactServiceFileAlone() throws {
		let place = try OwnedRuntimeFixtureDirectory.create(), bytes = Data("service".utf8), file = place.appendingPathComponent(Custody.Job.core.name)
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: place)) }
		try bytes.write(to: file)
		XCTAssertEqual(chmod(file.path, 0o644), 0)
		XCTAssertFalse(try Custody.fixtureRollback(parent: place, bytes: bytes, restart: false, afterPin: nil))
		XCTAssertTrue(try Custody.fixtureAdoptRollback(parent: place, bytes: bytes, restart: false))
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: place.path), [Custody.Job.core.name])
	}

	/// The service file changes at the very last answer of launchd: a started Core does not make it ours.
	func testAServiceFileChangedAtTheLastAnswerIsNotCommitted() throws {
		let fixture = scene.fixture, owner = try XCTUnwrap(scene.owner)
		var started = false, answers = 0, last = 0
		fixture.instead = { arguments in
			if arguments[0] == "kickstart" { started = true } else if started {
				answers += 1
				if answers == last { try Data("another".utf8).write(to: self.scene.plist) }
			}
			return nil
		}
		_ = try offMainThread { try owner.provisionAndStartCore() }
		XCTAssertGreaterThan(answers, 1)
		let whole = answers
		try renew()
		last = whole; answers = 0; started = false
		let changing = scene.fixture, second = try XCTUnwrap(scene.owner)
		changing.instead = fixture.instead
		XCTAssertThrowsError(try offMainThread { _ = try second.provisionAndStartCore() }) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .cleanupPending)
		}
		XCTAssertEqual(answers, whole)
		XCTAssertEqual(try Data(contentsOf: scene.plist), Data("another".utf8))
		XCTAssertTrue(try changing.contents(changing.support).contains(Custody.Job.core.ledgerName), "the debt stays written")
	}
}
#endif
