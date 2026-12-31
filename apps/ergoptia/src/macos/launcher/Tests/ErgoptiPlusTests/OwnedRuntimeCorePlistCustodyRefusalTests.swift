// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCorePlistCustodyRefusalTests.swift

// ==============================================================================
// MODULE: Owned Runtime Plist Custody Refusal Tests
// DESCRIPTION:
// What the service-file custody answers when the folder refuses it: a removal
// the system denies is never reported done, a ledger that is not a file is
// refused, and closing twice never closes somebody else's descriptor.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCorePlistCustodyRefusalTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Custody = OwnedRuntimeCorePlistCustody
	private let bytes = Data("<plist>exact</plist>\n".utf8)
	private var parent: URL!
	private var plist: String { parent.path + "/" + Custody.Job.core.name }
	private var ledger: String { parent.path + "/" + Custody.Job.core.ledgerName }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws {
		XCTAssertEqual(chmod(parent.path, 0o755), 0)
		try FileManager.default.removeItem(at: parent)
	}

	private func open(adopt: Bool = false, job: Custody.Job = .core) throws -> Custody {
		try Custody.fixtureOpen(job: job, parent: parent, bytes: bytes, adoptExisting: adopt)
	}

	private func exists(_ path: String) -> Bool {
		var value = stat()
		return lstat(path, &value) == 0
	}

	/// The folder still lists and reads, but the system refuses to add or remove a name in it.
	private func denyWrites(_ mode: mode_t = 0o500) throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		XCTAssertEqual(chmod(parent.path, mode), 0)
	}

	func testAServiceFileTheSystemWillNotRemoveIsNeverReportedRemoved() throws {
		do { try open().prepare() }
		try denyWrites()
		let custody = try open()
		XCTAssertTrue(custody.current())
		XCTAssertFalse(custody.rollbackUnregistered())
		XCTAssertTrue(exists(plist))
		XCTAssertTrue(exists(ledger), "the debt stays written")
	}

	func testALedgerTheSystemWillNotRemoveLeavesTheRollbackUndone() throws {
		try bytes.write(to: URL(fileURLWithPath: plist))
		XCTAssertEqual(chmod(plist, 0o644), 0)
		do { _ = try open(adopt: true) }
		try denyWrites()
		let custody = try open()
		XCTAssertFalse(custody.rollbackUnregistered())
		XCTAssertTrue(exists(ledger))
		XCTAssertTrue(exists(plist))
	}

	func testALoadedServiceIsNotCommittedWhileItsLedgerCannotBeRemoved() throws {
		do { try open(job: .virtualHID).prepare() }
		try denyWrites()
		let custody = try open(job: .virtualHID)
		XCTAssertFalse(custody.commitLoaded(OwnedRuntimeCoreLaunchctl.Observation(status: 0, bytes: Data())))
		XCTAssertTrue(exists(parent.path + "/" + Custody.Job.virtualHID.ledgerName))
	}

	func testAFolderThatCannotBeSearchedIsADebtNotAnAbsentLedger() throws {
		try denyWrites(0o400)
		XCTAssertThrowsError(try open()) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .cleanupPending)
		}
	}

	func testALedgerThatIsNotAPlainFileIsRefused() throws {
		XCTAssertEqual(mkfifo(ledger, 0o600), 0)
		XCTAssertEqual(chmod(ledger, 0o600), 0)
		// A Mac refuses to lock a pipe, so it stops there; Linux locks it, then refuses what it is.
		#if os(Linux)
		let refusal = OwnedRuntimeInstallFailure.protection
		#else
		let refusal = OwnedRuntimeInstallFailure.cleanupPending
		#endif
		XCTAssertThrowsError(try open()) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, refusal)
		}
		XCTAssertTrue(exists(ledger))
		XCTAssertFalse(exists(plist))
	}

	func testARefusedSecondCustodyKeepsNothingOpen() throws {
		let first = try open()
		let filesBefore = openFileCount()
		XCTAssertThrowsError(try open())
		XCTAssertEqual(openFileCount(), filesBefore)
		XCTAssertTrue(first.rollbackUnregistered())
	}

	/// A committed custody has closed its descriptors: releasing it later must not close
	/// whatever the program opened under the same numbers since.
	func testReleasingACommittedCustodyClosesNothingOfTheProgram() throws {
		var custody: Custody? = try open(job: .virtualHID)
		try custody?.prepare()
		XCTAssertEqual(custody?.commitLoaded(OwnedRuntimeCoreLaunchctl.Observation(status: 0, bytes: Data())), true)
		let others = (0..<32).map { _ in Darwin.open("/dev/null", O_RDONLY) }
		defer { for descriptor in others { Darwin.close(descriptor) } }
		custody = nil
		for descriptor in others {
			XCTAssertNotEqual(fcntl(descriptor, F_GETFD), -1, "descriptor \(descriptor)")
		}
	}
#endif
}
