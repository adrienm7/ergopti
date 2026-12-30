// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeStageRetirementTests.swift

// ==============================================================================
// MODULE: Owned Runtime Stage Retirement Tests
// DESCRIPTION:
// Who may publish the runtime and who may then remove the installer's own copy:
// each proof is asked again, a destination that cannot be looked at is never
// taken for free, and a copy touched since it was read stays.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeStageRetirementTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Install = OwnedRuntimeFirstInstallOwner
	private typealias Stage = OwnedRuntimeBootstrapStageOwner
	private var fixture: Fixture!
	/// The signer of the running helper alone, apart from the publisher's.
	private var helperSigner: Data?

	override func setUpWithError() throws { fixture = try Fixture(); separateTheSigner() }
	override func tearDownWithError() throws { try fixture.remove(); fixture = nil }
	private func renew() throws { try fixture.remove(); fixture = try Fixture(); separateTheSigner() }
	private func separateTheSigner() {
		helperSigner = nil
		let certificate = fixture.site.helper.surroundings.system.certificate
		fixture.site.helper.surroundings.system.certificate = { [unowned self] in helperSigner ?? certificate($0) }
	}

	private func owner() throws -> Install {
		try XCTUnwrap(Install.acquire(fixture.site.helper, place: fixture.place()))
	}
	private func published() throws -> Install {
		let install = try owner()
		try offMainThread { try install.publishFirstInstallation() }
		return install
	}
	private func copyIsWhole() -> Bool { FileManager.default.fileExists(atPath: fixture.program.path) }

	private func changes() -> [(String, () throws -> Void)] {
		[
			("the signer of the running helper", { self.helperSigner = Data("another".utf8) }),
			("the identity's user", { self.fixture.publisherUsers = (502, 502) }),
			("the lock", { XCTAssertEqual(unlink(self.fixture.support.path + "/.runtime-service-lifecycle-lock"), 0) }),
			("a carried file", { XCTAssertEqual(chmod(self.fixture.payload.appendingPathComponent("licence").path, 0o600), 0) }),
			("a file of the helper", { XCTAssertEqual(chmod(self.fixture.program.path, 0o700), 0) }),
		]
	}

	// =====================================
	// ===== 1.1) Who may publish ==========
	// =====================================

	func testAChangeWhileTheProductsAreValidatedGivesNoInstaller() throws {
		for index in 0..<changes().count {
			try renew()
			let (name, change) = changes()[index]
			fixture.site.helper.validateInstalled = { _, _ in try change() }
			XCTAssertNil(Install.acquire(fixture.site.helper, place: fixture.place()), name)
		}
	}

	func testAChangeAfterTheInstallerWasGivenPublishesNothing() throws {
		for index in 0..<changes().count {
			try renew()
			let (name, change) = changes()[index]
			let install = try owner()
			try change()
			XCTAssertThrowsError(try offMainThread { try install.publishFirstInstallation() }, name)
			XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.runtime.path), name)
		}
	}

	func testADestinationThatCannotBeLookedAtIsNotTakenForFree() throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		let install = try owner()
		XCTAssertEqual(chmod(fixture.services.path, 0o400), 0)
		defer { XCTAssertEqual(chmod(fixture.services.path, 0o755), 0) }
		XCTAssertThrowsError(try offMainThread { try install.publishFirstInstallation() }) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .destination)
		}
		XCTAssertEqual(install.snapshot(), .refused)
		XCTAssertEqual(try fixture.contents(fixture.support).filter { $0.hasPrefix(".runtime-install-") }, [])
	}

	// ==================================================
	// ===== 1.2) Who may remove the installer's copy ====
	// ==================================================

	func testTheCopyIsRemovedOnlyAfterThePublication() throws {
		let install = try owner()
		XCTAssertNil(Stage.acquire(afterPublication: install, fixture.site.helper), "nothing is published yet")
		try offMainThread { try install.publishFirstInstallation() }
		XCTAssertNotNil(Stage.acquire(afterPublication: install, fixture.site.helper))
		XCTAssertTrue(copyIsWhole(), "holding it removes nothing")
	}

	func testOnlyTheRunningAdministratorHelperInItsOwnPlaceIsRemoved() throws {
		let install = try published()
		let elsewhere = fixture.root.appendingPathComponent("Helper.app")
		try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: false)
		let cases: [(String, (inout OwnedRuntimeHelperSite) -> Void)] = [
			("another identifier", { $0.surroundings.identifier = { "other" } }),
			("another user", { $0.surroundings.users = { (501, 501) } }),
			("another bundle name", { $0.surroundings.bundle = { elsewhere.deletingLastPathComponent().appendingPathComponent("Other.app") } }),
			("outside the product's folder", { $0.surroundings.bundle = { elsewhere } }),
			("no running code", { $0.surroundings.principal = { (errSecCSReqFailed, nil) } }),
			("another program", { site in
				site.surroundings.path = { _ in elsewhere }
			}),
		]
		for (name, change) in cases {
			var site = fixture.site.helper
			change(&site)
			XCTAssertNil(Stage.acquire(afterPublication: install, site), name)
		}
		XCTAssertNotNil(Stage.acquire(afterPublication: install, fixture.site.helper))
	}

	/// The copy's folder carries the product's name in front of a unique identifier, nothing else.
	func testAFolderOfAnotherNameIsNotTheInstallersCopy() throws {
		let install = try published()
		let identifier = UUID().uuidString, prefix = ".runtime-installer-"
		for (name, accepted) in [(String(repeating: "x", count: prefix.count) + identifier, false),
								 (prefix + "stage", false), (prefix + identifier, true)] {
			var site = fixture.site.helper
			let bundle = fixture.support.appendingPathComponent(name).appendingPathComponent("Helper.app")
			try Fixture.write("helper", to: bundle.appendingPathComponent("program"), mode: 0o755)
			site.surroundings.bundle = { bundle }
			site.surroundings.path = { _ in bundle }
			XCTAssertEqual(Stage.acquire(afterPublication: install, site) != nil, accepted, name)
		}
	}

	func testAHelperThatLostItsRightsSinceRemovesNothing() throws {
		let cases: [(String, () -> Void)] = [
			("the rights", { self.fixture.users = (501, 501) }),
			("the name", { self.fixture.identifier = "other" }),
		]
		for (name, change) in cases {
			try renew()
			let install = try published()
			let stage = try XCTUnwrap(Stage.acquire(afterPublication: install, fixture.site.helper), name)
			change()
			XCTAssertFalse(stage.retire(), name)
			XCTAssertTrue(copyIsWhole(), name)
		}
	}

	func testARemovedCopyIsRemovedOnceAndClosesNothingElseLater() throws {
		let install = try published()
		var stage: Stage? = try XCTUnwrap(Stage.acquire(afterPublication: install, fixture.site.helper))
		XCTAssertEqual(stage?.retire(), true)
		XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.stage.path))
		XCTAssertEqual(stage?.retire(), true)
		let others = (0..<32).map { _ in Darwin.open("/dev/null", O_RDONLY) }
		defer { for descriptor in others { Darwin.close(descriptor) } }
		stage = nil
		for descriptor in others { XCTAssertNotEqual(fcntl(descriptor, F_GETFD), -1, "descriptor \(descriptor)") }
	}

	/// Only the system's change stamp moves: same bytes, same rights, same dates.
	func testAFileOfTheCopyTouchedSinceItWasReadIsKept() throws {
		let parent = try OwnedRuntimeFixtureDirectory.create()
		defer { XCTAssertNoThrow(try FileManager.default.removeItem(at: parent)) }
		let copy = parent.appendingPathComponent(".runtime-installer-stage")
		let program = copy.appendingPathComponent("Helper.app/program")
		try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
		try Data("program".utf8).write(to: program)
		XCTAssertEqual(chmod(program.path, 0o755), 0)
		XCTAssertFalse(try Stage.fixtureRetire(stage: copy) {
			usleep(LauncherTimings.testPoll.microseconds)
			XCTAssertEqual(chmod(program.path, 0o755), 0)
		})
		XCTAssertTrue(FileManager.default.fileExists(atPath: program.path))
	}
#endif
}
