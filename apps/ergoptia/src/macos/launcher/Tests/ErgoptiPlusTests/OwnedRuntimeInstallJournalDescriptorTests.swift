// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallJournalDescriptorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Journal Descriptor Tests
// DESCRIPTION:
// The numbers of the open files a journal works through: number zero is one like
// the others, the standard ones are left alone, and none may be missing.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallJournalDescriptorTests: XCTestCase {
	private typealias Journal = OwnedRuntimeInstallJournal
	private var helper: OwnedRuntimeHelperFixture!

	override func setUpWithError() throws { helper = try OwnedRuntimeHelperFixture() }
	override func tearDownWithError() throws { try helper?.remove(); helper = nil }
	private func bed() throws -> OwnedRuntimeJournalBed { try OwnedRuntimeJournalBed(helper) }
	/// Opens a file under a number no step would get.
	private func held(_ path: String) -> Int32 {
		let low = Darwin.open(path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(low) }
		return fcntl(low, F_DUPFD_CLOEXEC, 200)
	}

	// ==============================
	// ===== 1.1) The numbers =====
	// ==============================

	func testNumberZeroHoldsTheLedgerLikeAnother() throws {
		for taken in [false, true] {
			let bed = try bed()
			if taken { _ = try bed.create() }
			try withFree([], below: 3) {
				let journal = bed.operate(onLook: { if $0 == 2 { Darwin.close(STDIN_FILENO) } }, { taken ? Journal.acquire(bed.site) : Journal.create(bed.site) })
				XCTAssertEqual(journal.map { heldNumbers("descriptor", of: $0) }, [0], "\(taken)")
				XCTAssertEqual(installCause { try journal?.retireUnpublished() }, "accepted")
			}
			XCTAssertEqual(bed.state(), ["no ledger"])
		}
	}

	func testARefusedLedgerUnderNumberZeroIsClosed() throws {
		let bed = try bed()
		do { _ = try bed.create() }
		XCTAssertEqual(chmod(bed.files.ledger.path, 0o644), 0)
		try withFree([], below: 3) {
			XCTAssertNil(bed.operate(onLook: { if $0 == 2 { Darwin.close(STDIN_FILENO) } }, { Journal.acquire(bed.site) }))
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1)
			dup2(STDERR_FILENO, STDIN_FILENO)
		}
	}

	func testNumberZeroHoldsAStepsFilesLikeOthers() throws {
		let bed = try bed(), other = try self.bed()
		let removed = try bed.begin(), kept = try other.published()
		XCTAssertEqual(try withFree([0], below: 3) { installCause { try removed.retireUnpublished() } }, "accepted")
		XCTAssertEqual(try withFree([0], below: 3) { installCause { try kept.fixtureFinishPublished() } }, "accepted")
	}

	/// What a step keeps while it opens the next file never takes the place of standard input, output or error.
	func testAStepHoldsItsFoldersAboveTheStandardNumbersOnly() throws {
		let bed = try bed(), journal = try bed.create(), other = try self.bed(), published = try other.published(["file"])
		try bed.files.makeFolder()
		let stage = held(bed.files.stageURL.path)
		defer { Darwin.close(stage) }
		let record = { installCause { try journal.recordRoot(name: bed.files.stage, descriptor: stage) } }
		let finish = { installCause { try published.fixtureFinishPublished() } }
		XCTAssertEqual(try withFree([0, 1, 2], below: 3, last: true) { [record(), finish()] }, ["cleanupPending", "cleanupPending"])
		XCTAssertEqual(try withFree([3], below: 4, last: true) { record() }, "accepted")
		XCTAssertEqual(try withFree([0, 1, 3], below: 4, last: true) { finish() }, "accepted")
	}

	func testAStepWithoutRoomForItsFolderSaysSo() throws {
		let bed = try bed(), journal = try bed.create()
		try bed.files.makeFolder()
		let stage = Darwin.open(bed.files.stageURL.path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(stage) }
		XCTAssertEqual(try withRoom(for: 0) { installCause { try journal.recordRoot(name: bed.files.stage, descriptor: stage) } }, "cleanupPending")
		XCTAssertEqual(installCause { try journal.recordRoot(name: bed.files.stage, descriptor: stage) }, "accepted")
	}
}
#endif
