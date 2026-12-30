// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreProvisionRefusalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Provision Refusal Tests
// DESCRIPTION:
// What the administrator helper must still be before it provisions the Core: it
// names the check that failed, asks every one of them again before it acts, and
// gives back its observations and its lock only when nothing was started.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreProvisionRefusalTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Provision = OwnedRuntimeCoreProvisionOwner
	private var fixture: Fixture!
	/// The signer of the running helper alone, apart from the publisher's.
	private var helperSigner: Data?

	override func setUpWithError() throws { try renew() }
	override func tearDownWithError() throws { try fixture.remove(); fixture = nil }

	private func renew() throws {
		try fixture?.remove()
		fixture = try Fixture()
		try fixture.writeInstalled()
		helperSigner = nil
		let certificate = fixture.site.helper.surroundings.system.certificate
		fixture.site.helper.surroundings.system.certificate = { [unowned self] in helperSigner ?? certificate($0) }
	}

	/// The publisher is read for the lock, then can no longer be read.
	private func publishOnce() {
		let publisher = fixture.site.helper.publisher
		var reads = 0
		fixture.site.helper.publisher = { reads += 1; return reads == 1 ? publisher() : nil }
	}

	private func acquire() throws -> (owner: Provision?, trail: [String]) {
		let site = fixture.site
		let answer = try capturingInstallTrail { try offMainThread { Provision.acquire(site) } }
		return (answer.result, answer.trail)
	}
	private func held() throws -> Provision { try XCTUnwrap(try acquire().owner) }
	private func write(_ name: String) throws { try Data("x".utf8).write(to: fixture.support.appendingPathComponent(name)) }
	private func assertRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "", line: UInt = #line,
							   _ body: @escaping () throws -> Void) {
		XCTAssertThrowsError(try offMainThread(body), name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
	}

	func testTheMainThreadIsNeverGivenAProvision() throws {
		XCTAssertNil(Provision.acquire(fixture.site))
		let owner = try held()
		XCTAssertThrowsError(try owner.provisionAndStartCore()) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .principal)
		}
		XCTAssertFalse(owner.holdsPlistCustody())
		XCTAssertEqual(fixture.asked, [])
	}

	func testEachMissingProofIsNamedAndGivesNoProvision() throws {
		let cases: [(String, () throws -> Void)] = [
			("core-provision-bundle", { self.fixture.site.helper.surroundings.identifier = { "other" } }),
			("core-provision-publisher", { self.publishOnce() }),
			("core-provision-principal", { self.fixture.site.helper.surroundings.principal = { (errSecCSReqFailed, nil) } }),
			("core-provision-principal", { self.helperSigner = Data("another".utf8) }),
			("core-provision-lifecycle", { try self.write(".runtime-install-journal") }),
		]
		for (note, lose) in cases {
			try renew()
			try lose()
			let answer = try acquire()
			XCTAssertNil(answer.owner, note)
			XCTAssertEqual(answer.trail.last, note)
		}
	}

	func testTheStepThatRefusedTheInstalledRuntimeIsNamed() throws {
		let cases: [(String, () throws -> Void)] = [
			("payload-match", { try Fixture.write("other", to: self.fixture.runtime.appendingPathComponent("licence")) }),
			("idle-revision", {
				try self.fixture.writeProducts(in: self.fixture.payload, revision: "2")
				try self.fixture.writeProducts(in: self.fixture.runtime, revision: "2")
			}),
			("signed-products", { self.fixture.site.helper.validateSigned = { _, _ in throw OwnedRuntimeInstallFailure.signature } }),
		]
		for (step, lose) in cases {
			try renew()
			try lose()
			let answer = try acquire()
			XCTAssertNil(answer.owner, step)
			XCTAssertTrue(answer.trail.last?.hasPrefix("core-provision-" + step + "-") == true, "\(step) \(answer.trail)")
		}
	}

	/// The system takes something back while the signatures are read: the last look refuses it.
	func testALossWhileTheProductsAreValidatedIsSeen() throws {
		let losses: [(String, () throws -> Void)] = [
			("a file of the helper", { XCTAssertEqual(chmod(self.fixture.program.path, 0o700), 0) }),
			("a file of the runtime", { XCTAssertEqual(chmod(self.fixture.runtime.appendingPathComponent("licence").path, 0o600), 0) }),
			("the identity's user", { self.fixture.publisherUsers = (502, 502) }),
			("the signer of the running helper", { self.helperSigner = Data("another".utf8) }),
			("the lock", { XCTAssertEqual(unlink(self.fixture.support.path + "/.runtime-service-lifecycle-lock"), 0) }),
			("an install's journal", { try self.write(".runtime-install-journal") }),
		]
		for (name, lose) in losses {
			try renew()
			fixture.site.helper.validateSigned = { _, _ in try lose() }
			let answer = try acquire()
			XCTAssertNil(answer.owner, name)
			XCTAssertTrue(answer.trail.last?.hasPrefix("core-provision-verify-") == true, "\(name) \(answer.trail)")
		}
	}

	func testEveryProofIsAskedAgainBeforeTheServiceFileIsGiven() throws {
		let losses: [(String, OwnedRuntimeInstallFailure, () throws -> Void)] = [
			("the effective rights", .principal, { self.fixture.users = (0, 501) }),
			("the identity's user", .principal, { self.fixture.publisherUsers = (502, 502) }),
			("the signer of the running helper", .principal, { self.helperSigner = Data("another".utf8) }),
			("an install's journal", .principal, { try self.write(".runtime-install-journal") }),
			("a file of the helper", .principal, { XCTAssertEqual(chmod(self.fixture.program.path, 0o700), 0) }),
			("a file of the runtime", .mutated, { XCTAssertEqual(chmod(self.fixture.runtime.appendingPathComponent("licence").path, 0o600), 0) }),
		]
		for (name, expected, lose) in losses {
			try renew()
			let owner = try held()
			XCTAssertEqual(try owner.fixedPlistBytes(), try Provision.fixturePlist(), name)
			try lose()
			assertRefuses(expected, name) { _ = try owner.fixedPlistBytes() }
			assertRefuses(expected, name) { try owner.verifyForPlistCustody() }
			XCTAssertFalse(owner.retireUntouchedObservations(), name)
		}
	}

	/// A repair that started nothing hands everything back, so the next one is admitted at once.
	func testAnUntouchedProvisionGivesBackItsLockAndItsFiles() throws {
		let owner = try held()
		XCTAssertNil(try acquire().owner, "one helper holds the installation")
		XCTAssertFalse(owner.holdsPlistCustody())
		XCTAssertFalse(owner.touchedService())
		XCTAssertFalse(owner.rollbackUnregisteredPlist(), "there is no service file to take back")
		XCTAssertFalse(owner.retireCommittedObservations(), "nothing was committed")
		let files = openFileCount()
		XCTAssertTrue(owner.retireUntouchedObservations())
		XCTAssertLessThan(openFileCount(), files)
		assertRefuses(.principal) { try owner.verifyForPlistCustody() }
		XCTAssertFalse(owner.retireUntouchedObservations())
		XCTAssertNotNil(try acquire().owner)
	}

	func testAStartStoppedBeforeLaunchdIsAskedKeepsOnlyARemovableServiceFile() throws {
		try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist))
		try Fixture.write("{}", to: fixture.support.appendingPathComponent("RemapRuntime/config/core.json"))
		let owner = try held()
		assertRefuses(.source) { _ = try owner.provisionAndStartCore() }
		XCTAssertTrue(owner.holdsPlistCustody())
		XCTAssertFalse(owner.touchedService())
		XCTAssertFalse(owner.retireUntouchedObservations())
		assertRefuses(.destination, "a second start") { _ = try owner.provisionAndStartCore() }
		assertRefuses(.cleanupPending, "no service was asked") { try owner.withCoreNamespace { _ in } }
		XCTAssertTrue(owner.rollbackUnregisteredPlist())
		XCTAssertEqual(try fixture.contents(fixture.services), [])
	}

	func testAStartLaunchdRefusedIsServiceDebt() throws {
		try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist))
		fixture.instead = { $0[0] == "bootstrap" ? .init(status: 5, bytes: Data()) : nil }
		let owner = try held()
		assertRefuses(.cleanupPending) { _ = try owner.provisionAndStartCore() }
		XCTAssertTrue(owner.touchedService())
		XCTAssertTrue(owner.holdsPlistCustody())
		XCTAssertFalse(owner.rollbackUnregisteredPlist())
		XCTAssertEqual(try fixture.contents(fixture.services), [Fixture.corePlist])
		XCTAssertNoThrow(try offMainThread { try owner.withCoreNamespace { _ in } }, "the debt stays in this custody")
	}

	// ======================================
	// ===== 1.1) The data folders ==========
	// ======================================

	func testAFolderOfTheRuntimeThatOthersMayWriteIsRefused() throws {
		let data = fixture.support.appendingPathComponent("RemapRuntime")
		try FileManager.default.createDirectory(at: data, withIntermediateDirectories: false)
		XCTAssertEqual(chmod(data.path, 0o775), 0)
		XCTAssertThrowsError(try Provision.fixturePrepareDirectories(parent: fixture.support)) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection)
		}
		XCTAssertEqual(try fixture.contents(data), [])
	}

	func testAConfigurationFolderThatCannotBeReadIsNotTakenForEmpty() throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		let config = fixture.support.appendingPathComponent("config")
		try FileManager.default.createDirectory(at: config, withIntermediateDirectories: false)
		XCTAssertEqual(chmod(config.path, 0o400), 0)
		defer { XCTAssertEqual(chmod(config.path, 0o755), 0) }
		XCTAssertFalse(try Provision.fixtureConfigurationAbsent(parent: config))
	}
#endif
}
