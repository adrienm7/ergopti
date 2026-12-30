// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeHelperAdmissionTests.swift

// ==============================================================================
// MODULE: Owned Runtime Helper Admission Tests
// DESCRIPTION:
// Who may touch the installed runtime: root, running the staged helper this
// product signed. Each owner of the installation is refused for one difference
// at a time, and holds nothing once refused.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeHelperAdmissionTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private var fixture: Fixture!
	private var files = 0
	private let journal = ".runtime-install-journal"

	override func setUpWithError() throws { files = steadyOpenFileCount(); fixture = try Fixture() }
	override func tearDownWithError() throws {
		try fixture.remove(); fixture = nil
		assertOpenFiles(comeBackTo: files, "a refused owner holds nothing")
	}
	private func renew() throws { try fixture.remove(); fixture = try Fixture() }

	/// One difference with the helper this product stages, whatever it is about to do.
	private func strangers() -> [(String, () -> Void)] {
		[("a user", { self.fixture.users = (501, 501) }), ("root for a user", { self.fixture.users = (501, 0) }), ("a user for root", { self.fixture.users = (0, 501) }),
		 ("the launcher", { self.fixture.identifier = Identifiers.BundleIds.launcher }), ("no name", { self.fixture.identifier = nil }),
		 ("a bare program", { let program = self.fixture.program; self.fixture.site.helper.surroundings.bundle = { program } }),
		 ("no identity", { self.fixture.site.helper.publisher = { nil } }), ("no code", { self.fixture.principalStatus = errSecCSUnsigned }),
		 ("an unsigned helper", { self.fixture.helperStatus = errSecCSUnsigned }),
		 ("a helper of another role", { self.fixture.helperFields = self.fixture.coreFields }),
		 ("another signer than its identity's", {
			let own = self.fixture.site.helper.publisher, fixture = self.fixture!, signer = fixture.leaf
			fixture.site.helper.publisher = { let identity = own(); fixture.leaf = signer + Data([1]); return identity }
		 })]
	}
	private func assertRefusesStrangers(_ admitted: () throws -> Bool, prepare: () throws -> Void = {}, line: UInt = #line) throws {
		try prepare()
		XCTAssertTrue(try admitted(), "the helper itself", line: line)
		for index in 0..<strangers().count {
			try renew(); try prepare()
			let (name, change) = strangers()[index]
			change()
			XCTAssertFalse(try admitted(), name, line: line)
		}
		try renew()
	}

	func testOnlyTheStagedHelperPublishes() throws {
		try assertRefusesStrangers { OwnedRuntimeFirstInstallOwner.acquire(self.fixture.site.helper, place: self.fixture.place()) != nil }
	}
	func testOnlyTheStagedHelperProvisions() throws {
		try assertRefusesStrangers({ try offMainThread { OwnedRuntimeCoreProvisionOwner.acquire(self.fixture.site) != nil } }, prepare: { try self.fixture.writeInstalled() })
	}
	func testOnlyTheStagedHelperHoldsTheRunningCore() throws {
		try assertRefusesStrangers({ try offMainThread { OwnedRuntimeCoreServiceOwner.acquire(self.fixture.site) != nil } },
								   prepare: { try self.fixture.writeInstalled(); try self.fixture.startCore() })
	}

	func testTheHelpersOwnersNeverBlockTheMainThread() throws {
		try fixture.writeInstalled(); try fixture.startCore()
		XCTAssertNil(OwnedRuntimeCoreProvisionOwner.acquire(fixture.site))
		XCTAssertNil(OwnedRuntimeCoreServiceOwner.acquire(fixture.site))
		XCTAssertEqual(fixture.asked, [])
		let owner = try XCTUnwrap(OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place()))
		XCTAssertThrowsError(try owner.publishFirstInstallation()) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .destination) }
		XCTAssertEqual(owner.snapshot(), .held)
	}

	// ==========================
	// ===== 1.1) Journal =====
	// ==========================

	func testOnlyTheStagedHelperOpensTheJournal() throws {
		let site = { self.fixture.site.helper }
		// The identity is not asked again here: the journal reads the helper's own signature.
		for (name, change) in strangers().prefix(6) + strangers()[7...9] {
			change()
			XCTAssertNil(OwnedRuntimeInstallJournal.create(site()), name)
			XCTAssertEqual(try fixture.contents(fixture.support).filter { $0 == journal }, [], name)
			try renew()
		}
	}

	func testAJournalLeftBehindIsTakenUpAndNeverReplaced() throws {
		let site = fixture.site.helper
		XCTAssertNil(OwnedRuntimeInstallJournal.acquire(site), "there is none")
		do {
			let first = try XCTUnwrap(OwnedRuntimeInstallJournal.create(site))
			XCTAssertNil(OwnedRuntimeInstallJournal.create(site), "a second install")
			XCTAssertNil(OwnedRuntimeInstallJournal.acquire(site), "still held")
			withExtendedLifetime(first) {}
		}
		XCTAssertNil(OwnedRuntimeInstallJournal.create(site), "left behind")
		fixture.leaf = Data("another".utf8)
		XCTAssertNil(OwnedRuntimeInstallJournal.acquire(site), "of another signer")
		fixture.leaf = Data("one signer".utf8)
		let taken = try XCTUnwrap(OwnedRuntimeInstallJournal.acquire(site))
		for loss in [{ self.fixture.users = (501, 501) }, { self.fixture.leaf = Data("another".utf8) }, { XCTAssertEqual(chmod(self.fixture.program.path, 0o700), 0) }] {
			let users = fixture.users, leaf = fixture.leaf
			loss()
			XCTAssertThrowsError(try taken.retireUnpublished())
			fixture.users = users; fixture.leaf = leaf
			XCTAssertEqual(try fixture.contents(fixture.support).contains(journal), true)
		}
	}
	func testAnEmptyJournalIsRetired() throws {
		let taken = try XCTUnwrap(OwnedRuntimeInstallJournal.create(fixture.site.helper))
		try taken.retireUnpublished()
		XCTAssertEqual(try fixture.contents(fixture.support).contains(journal), false)
	}

	// ============================
	// ===== 1.2) First install =====
	// ============================

	private func publish() throws -> OwnedRuntimeFirstInstallOwner? {
		let owner = OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place())
		try owner.map { owner in try offMainThread { try owner.publishFirstInstallation() } }
		return owner
	}

	func testAHelperWithoutItsProductsPublishesNothing() throws {
		for (name, change) in [
			("no resources", { self.fixture.site.helper.resources = { nil } }), ("no products", { try FileManager.default.removeItem(at: self.fixture.payload) }),
			("other products", { self.fixture.site.helper.validateInstalled = { _, _ in throw OwnedRuntimeInstallFailure.signature } }),
			("products changed while they are checked", {
				let licence = self.fixture.payload.appendingPathComponent("licence").path
				self.fixture.site.helper.validateInstalled = { _, _ in XCTAssertEqual(chmod(licence, 0o600), 0) }
			}),
			("a helper changed while they are checked", {
				let program = self.fixture.program.path
				self.fixture.site.helper.validateInstalled = { _, _ in XCTAssertEqual(chmod(program, 0o700), 0) }
			}),
			("rights lost while they are checked", { self.fixture.site.helper.validateInstalled = { [fixture = self.fixture!] _, _ in fixture.leaf = Data("another".utf8) } }),
		] as [(String, () throws -> Void)] {
			try change()
			XCTAssertNil(OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place()), name)
			fixture.answerWell()
			let lock = OwnedRuntimeServiceLifecycleLock.acquireExclusive(fixture.site.helper)
			XCTAssertEqual(lock?.retire(), true, "\(name): the lock is free again")
			try renew()
		}
	}

	func testTheProductsAreCheckedWithTheHelpersSigner() throws {
		var checked: [String] = []
		fixture.site.helper.validateInstalled = { checked.append($0.lastPathComponent + " " + String(decoding: $1, as: UTF8.self)) }
		let owner = try publish()
		XCTAssertEqual(owner?.snapshot(), .filesPublished)
		XCTAssertEqual(checked.count, 3)
		XCTAssertEqual(checked.first, "OwnedRuntime one signer")
		XCTAssertEqual(checked.last, "Runtime one signer")
	}

	func testTwoInstallsNeverRunTogether() throws {
		let first = OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place())
		XCTAssertNotNil(first)
		XCTAssertNil(OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place()))
	}

	func testAPublicationLendsItsLockOnlyOnceItIsWhole() throws {
		let owner = try XCTUnwrap(OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place()))
		XCTAssertFalse(owner.authorizesBootstrapStageRetirement())
		XCTAssertThrowsError(try owner.withPublishedNamespace { _ in XCTFail("not published") }) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .cleanupPending) }
		XCTAssertNil(OwnedRuntimeCoreProvisionOwner.acquire(afterPublication: owner, fixture.site))
		XCTAssertNil(OwnedRuntimeBootstrapStageOwner.acquire(afterPublication: owner, fixture.site.helper))
		try offMainThread { try owner.publishFirstInstallation() }
		XCTAssertTrue(owner.authorizesBootstrapStageRetirement())
		XCTAssertTrue(try owner.withPublishedNamespace { $0.current() })
		XCTAssertFalse(owner.rollbackUnpublishedFiles())
		fixture.leaf = Data("another".utf8)
		XCTAssertFalse(owner.authorizesBootstrapStageRetirement())
		XCTAssertThrowsError(try owner.withPublishedNamespace { _ in XCTFail("not its signer") }) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .principal) }
	}

	func testAnInstallThatStoppedHalfwayIsRolledBack() throws {
		var checks = 0
		fixture.site.helper.validateInstalled = { _, _ in checks += 1; if checks == 2 { throw OwnedRuntimeInstallFailure.signature } }
		let owner = try XCTUnwrap(OwnedRuntimeFirstInstallOwner.acquire(fixture.site.helper, place: fixture.place()))
		XCTAssertThrowsError(try offMainThread { try owner.publishFirstInstallation() })
		XCTAssertEqual(owner.snapshot(), .cleanupPending)
		XCTAssertTrue(owner.rollbackUnpublishedFiles())
		XCTAssertEqual(owner.snapshot(), .refused)
		XCTAssertEqual(try fixture.contents(fixture.support).count, 2, "the lock and the helper")
	}

	// =================================
	// ===== 1.3) The files alone =====
	// =================================

	func testTheInstallOfTheFilesAloneRemovesItsHelper() throws {
		XCTAssertEqual(OwnedRuntimeInstallerEntry.runFirstInstallation(fixture.site.helper, place: fixture.place()), .filesPublishedStagingRetired)
		XCTAssertEqual(try fixture.contents(fixture.support), [".runtime-service-lifecycle-lock", "Runtime"])
		XCTAssertEqual(OwnedRuntimeInstallerEntry.runFirstInstallation(fixture.site.helper, place: fixture.place()), .refused, "the helper is gone")
	}
	func testTheInstallOfTheFilesAloneSaysWhereItStopped() throws {
		typealias Entry = OwnedRuntimeInstallerEntry
		fixture.helperPlace = fixture.root
		XCTAssertEqual(Entry.runFirstInstallation(fixture.site.helper, place: fixture.place()), .refused)
		try renew()
		try fixture.writeInstalled()
		XCTAssertEqual(Entry.runFirstInstallation(fixture.site.helper, place: fixture.place()), .refused, "one is installed")
		try renew()
		var place = fixture.place()
		place.finishJournal = { _ in throw OwnedRuntimeInstallFailure.cleanupPending }
		XCTAssertEqual(Entry.runFirstInstallation(fixture.site.helper, place: place), .cleanupPending)
		try renew()
		try Fixture.write("notes", to: fixture.stage.appendingPathComponent("notes"))
		XCTAssertEqual(Entry.runFirstInstallation(fixture.site.helper, place: fixture.place()), .filesPublishedCleanupPending)
		XCTAssertEqual(try fixture.contents(fixture.stage), ["Helper.app", "notes"])
	}

	func testTheHelperRemovesOnlyItsOwnStage() throws {
		func stage(_ name: String, _ change: (inout OwnedRuntimeHelperSite) throws -> Void = { _ in }) throws -> Bool {
			try renew()
			let owner = try publish()
			try change(&fixture.site.helper)
			let stage = OwnedRuntimeBootstrapStageOwner.acquire(afterPublication: try XCTUnwrap(owner), fixture.site.helper)
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.helper.path), name)
			return stage != nil
		}
		XCTAssertTrue(try stage("its own"))
		XCTAssertTrue(try stage("named by its program") { $0.surroundings.path = { [program = self.fixture.program] _ in program } })
		let other = fixture.root
		let changes: [(String, (inout OwnedRuntimeHelperSite) throws -> Void)] = [
			("another support folder", { $0.support = other }), ("a path elsewhere", { $0.surroundings.path = { _ in other } }), ("no path", { $0.surroundings.path = { _ in nil } }),
			("no code", { $0.surroundings.principal = { (errSecCSUnsigned, nil) } }), ("no file", { $0.surroundings.system.staticCode = { _ in (errSecCSUnsigned, nil) } }),
			("a user", { $0.surroundings.users = { (501, 501) } }), ("the launcher", { $0.surroundings.identifier = { Identifiers.BundleIds.launcher } }),
			("another bundle", { $0.surroundings.bundle = { [stage = self.fixture.stage] in stage.appendingPathComponent("Other.app") } }),
			("another folder", { $0.surroundings.bundle = { [support = self.fixture.support] in support.appendingPathComponent("stage/Helper.app") } }),
			("a folder without its number", { $0.surroundings.bundle = { [support = self.fixture.support] in support.appendingPathComponent(".runtime-installer-1/Helper.app") } }),
			("a stage with more in it", { _ in try Fixture.write("notes", to: self.fixture.stage.appendingPathComponent("notes")) }),
		]
		for (name, change) in changes { XCTAssertFalse(try stage(name, change), name) }
	}
	func testAStageIsRemovedOnlyWithTheRightsItWasTakenWith() throws {
		let owner = try XCTUnwrap(try publish())
		let stage = try XCTUnwrap(OwnedRuntimeBootstrapStageOwner.acquire(afterPublication: owner, fixture.site.helper))
		for loss in [{ self.fixture.users = (501, 501) }, { self.fixture.users = (0, 501) }, { self.fixture.identifier = Identifiers.BundleIds.launcher }] {
			loss()
			XCTAssertFalse(stage.retire())
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.program.path))
			fixture.users = (0, 0); fixture.identifier = Identifiers.SigningIds.runtimeInstaller
		}
		XCTAssertTrue(stage.retire())
		XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stage.path))
		XCTAssertTrue(stage.retire(), "once is enough")
	}
#endif
}
