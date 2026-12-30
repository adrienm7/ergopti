// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCoreServiceRefusalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Service Refusal Tests
// DESCRIPTION:
// Who may observe and give back the running Core, what a job description must
// not slip in, and what the held service file refuses once it has changed.
// ==============================================================================

import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCoreServiceRefusalTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Fixture = OwnedRuntimeHelperFixture
	private typealias Owner = OwnedRuntimeCoreServiceOwner
	private typealias ServiceFile = OwnedRuntimeCoreServicePlist
	private var fixture: Fixture!

	override func setUpWithError() throws { fixture = try Fixture(); try fixture.writeInstalled() }
	override func tearDownWithError() throws { try fixture.remove(); fixture = nil }

	// =====================================
	// ===== 1.1) Who may hold it ==========
	// =====================================

	func testTheMainThreadIsNeverGivenTheCore() throws {
		try fixture.startCore()
		XCTAssertNil(Owner.acquire(fixture.site))
		let owner = try offMainThread { Owner.acquire(self.fixture.site) }
		XCTAssertEqual(try offMainThread { owner?.requestRetirement() }, true)
		XCTAssertNil(owner?.retiredCore(), "the proof is not built on the main thread either")
		XCTAssertNotNil(try offMainThread { owner?.retiredCore() })
	}

	func testAHelperThatIsNotTheAdministratorsOwnIsGivenNothing() throws {
		try fixture.startCore()
		var other = fixture.site
		other.helper.surroundings.identifier = { "other" }
		XCTAssertNil(try offMainThread { Owner.acquire(other) })
		var unsigned = fixture.site
		unsigned.helper.surroundings.principal = { (errSecCSReqFailed, nil) }
		XCTAssertNil(try offMainThread { Owner.acquire(unsigned) })
		XCTAssertEqual(fixture.asked, [], "launchd is not even asked")
	}

	/// The Core a provision started is observed and released by that provision alone.
	func testOnlyTheProvisionThatStartedTheCoreMayReleaseIt() throws {
		try FileManager.default.removeItem(at: fixture.services.appendingPathComponent(Fixture.corePlist))
		let second = try Fixture()
		defer { XCTAssertNoThrow(try second.remove()) }
		try second.writeInstalled()
		let other = try XCTUnwrap(try offMainThread { OwnedRuntimeCoreProvisionOwner.acquire(second.site) })
		let provision = try XCTUnwrap(try offMainThread { OwnedRuntimeCoreProvisionOwner.acquire(self.fixture.site) })
		let core = try offMainThread { try provision.provisionAndStartCore() }
		XCTAssertFalse(try offMainThread { core.startedCoreObservation(forProvision: other) })
		XCTAssertFalse(try offMainThread { core.retireStartedObservation(forProvision: other) })
		XCTAssertTrue(try offMainThread { core.startedCoreObservation(forProvision: provision) })
		let files = openFileCount()
		XCTAssertTrue(try offMainThread { core.retireStartedObservation(forProvision: provision) })
		XCTAssertLessThan(openFileCount(), files, "its observations are given back at once")
		XCTAssertFalse(try offMainThread { core.startedCoreObservation(forProvision: provision) })
		XCTAssertTrue(try offMainThread { core.retireStartedObservation(forProvision: provision) })
		XCTAssertFalse(try offMainThread { core.retireStartedObservation(forProvision: other) })
		XCTAssertTrue(try offMainThread { provision.retireCommittedObservations() }, "the lock stayed the provision's")
		XCTAssertTrue(try offMainThread { provision.retireCommittedObservations() })
		XCTAssertFalse(fixture.asked.contains { $0.hasPrefix("bootout") }, "the Core keeps running")
	}

	// ==========================================
	// ===== 1.2) The job's description =========
	// ==========================================

	func testNothingIsSlippedIntoAJobDescription() throws {
		let described = Fixture.description(of: 4321)
		XCTAssertEqual(Owner.fixtureJobPID(described), 4321)
		XCTAssertNil(Owner.fixtureJobPID("\n" + described), "a line before the job")
		XCTAssertNil(Owner.fixtureJobPID(described.replacingOccurrences(of: "\tstate", with: "\tnote = \0\n\tstate")))
		let nested = described.replacingOccurrences(of: "\t\t\(Fixture.coreProgram)\n",
			with: "\t\t\(Fixture.coreProgram)\n\t\tmore = {\n\t\t}\n\t\t--another\n")
		XCTAssertNil(Owner.fixtureJobPID(nested), "an argument after a block is still an argument")
	}

	func testADescriptionIsReadUpToItsLimitExactly() {
		let described = Fixture.description(of: 4321)
		let padded = { (size: Int) -> String in
			let note = "\tnote = "
			let room = size - described.utf8.count - note.utf8.count - 1
			return described.replacingOccurrences(of: "\tstate", with: note + String(repeating: "a", count: room) + "\n\tstate")
		}
		XCTAssertEqual(padded(131_072).utf8.count, 131_072)
		XCTAssertEqual(Owner.fixtureJobPID(padded(131_072)), 4321)
		XCTAssertNil(Owner.fixtureJobPID(padded(131_073)))
	}

	// ==========================================
	// ===== 1.3) The held service file =========
	// ==========================================

	private func serviceFile(_ size: Int, mode: mode_t = 0o644) throws -> URL {
		let file = fixture.root.appendingPathComponent("service-" + UUID().uuidString)
		try Data(repeating: 97, count: size).write(to: file)
		XCTAssertEqual(chmod(file.path, mode), 0)
		return file
	}

	func testAServiceFileHasAContentOfBoundedSize() throws {
		for size in [1, 65_536] { XCTAssertEqual(try ServiceFile.fixture(file: serviceFile(size)).bytes.count, size) }
		for size in [0, 65_537] {
			XCTAssertThrowsError(try ServiceFile.fixture(file: serviceFile(size)), "\(size)") {
				XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .source)
			}
		}
	}

	func testOnlyRightsThatLetOthersChangeItAreRefused() throws {
		XCTAssertNoThrow(try ServiceFile.fixture(file: serviceFile(8, mode: 0o755)))
		for mode: mode_t in [0o664, 0o646, 0o4644] {
			XCTAssertThrowsError(try ServiceFile.fixture(file: serviceFile(8, mode: mode)), String(mode, radix: 8))
		}
	}

	func testAServiceFileWhoseRightsChangedIsNoLongerTheOneRead() throws {
		let file = try serviceFile(8)
		let held = try ServiceFile.fixture(file: file)
		XCTAssertNoThrow(try held.verify())
		usleep(LauncherTimings.testPoll.microseconds)
		XCTAssertEqual(chmod(file.path, 0o600), 0)
		XCTAssertThrowsError(try held.verify()) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .protection)
		}
	}

	func testAReleasedServiceFileHoldsNothingAndAnswersNoMore() throws {
		let file = try serviceFile(8)
		let files = openFileCount()
		let held = try ServiceFile.fixture(file: file)
		XCTAssertTrue(held.retire())
		XCTAssertEqual(openFileCount(), files)
		XCTAssertTrue(held.retire(), "releasing twice closes nothing more")
		XCTAssertThrowsError(try held.verify()) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .cleanupPending)
		}
	}

	func testTheProductsServiceFileMustBelongToTheAdministrator() throws {
		try XCTSkipIf(getuid() == 0, "this folder is the administrator's then")
		XCTAssertThrowsError(try ServiceFile(file: serviceFile(8)))
	}
#endif
}
