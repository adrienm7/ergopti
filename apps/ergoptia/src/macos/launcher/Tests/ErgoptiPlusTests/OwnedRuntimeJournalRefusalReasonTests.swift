// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeJournalRefusalReasonTests.swift

// ==============================================================================
// MODULE: Owned Runtime Journal Refusal Reason Tests
// DESCRIPTION:
// The reason an install log gives when the journal refuses a record, the names
// it takes for a stage, and what a refused second install leaves open.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeJournalRefusalReasonTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var fixture: OwnedRuntimeJournalFixture!

	override func setUpWithError() throws { fixture = try OwnedRuntimeJournalFixture() }
	override func tearDown() { fixture = nil }

	private func withDescriptor(_ body: (Int32) throws -> Void) throws {
		let descriptor = Darwin.open(fixture.stageURL.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
		XCTAssertGreaterThanOrEqual(descriptor, 0)
		defer { Darwin.close(descriptor) }
		try body(descriptor)
	}

	func testEachRefusedRecordNamesWhyInTheLog() throws {
		let journal = try OwnedRuntimeInstallJournal.fixtureCreate(parent: fixture.parent)
		try fixture.makeFolder()
		try withDescriptor { descriptor in
			assertJournalRefuses(.refusedSource("journal-no-root-App"), "before the stage") {
				try journal.recordCreated(relative: "App", descriptor: descriptor)
			}
			assertJournalRefuses(.refusedSource("journal-root-name"), "not a stage name") {
				try journal.recordRoot(name: "Runtime", descriptor: descriptor)
			}
			try journal.recordRoot(name: fixture.stage, descriptor: descriptor)
			assertJournalRefuses(.refusedSource("journal-root-after-1"), "a second stage") {
				try journal.recordRoot(name: fixture.stage, descriptor: descriptor)
			}
			let path = fixture.stage + "/.."
			assertJournalRefuses(.refusedSource("journal-relative-\(path.utf8.count)-.."), "outside the stage") {
				try journal.recordCreated(relative: "..", descriptor: descriptor)
			}
		}
	}

	/// The identifier alone is not enough: the name in front of it is the installer's own.
	func testAFolderNamedAfterSomethingElseIsNotAStage() throws {
		let identifier = "00000000-0000-4000-8000-000000000000"
		let stage = ".runtime-install-"
		let other = String(repeating: "x", count: stage.count) + identifier
		let line = #"{"kind":"created","path":"\#(other)","device":1,"inode":2,"owner":3,"directory":true}"#
		try fixture.writeLedger(#"{"kind":"header-v2","leaf":"fixture-only"}"# + "\n" + line + "\n")
		assertJournalRefuses(.cleanupPending) { _ = try fixture.recover() }
	}

	func testARefusedSecondInstallKeepsNothingOpen() throws {
		let first = try OwnedRuntimeInstallJournal.fixtureCreate(parent: fixture.parent)
		let filesBefore = openFileCount()
		assertJournalRefuses(.cleanupPending, "the first holds the ledger") { _ = try fixture.recover() }
		XCTAssertEqual(openFileCount(), filesBefore)
		XCTAssertNoThrow(try first.retireUnpublished())
	}
#endif
}
