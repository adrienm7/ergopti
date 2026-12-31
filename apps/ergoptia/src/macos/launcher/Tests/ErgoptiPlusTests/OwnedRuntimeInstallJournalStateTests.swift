// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallJournalStateTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Journal State Tests
// DESCRIPTION:
// A step asked out of its turn writes nothing in the ledger, a refusal says why
// and closes what it opened, and the text and the file of a ledger are taken
// only as an install leaves them.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallJournalStateTests: XCTestCase {
	private typealias Journal = OwnedRuntimeInstallJournal
	private let header = #"{"kind":"header-v2","leaf":"fixture-only"}"#
	private var fixture: OwnedRuntimeJournalFixture!

	override func setUpWithError() throws { fixture = try OwnedRuntimeJournalFixture() }
	override func tearDown() { fixture = nil }

	private func ledger() throws -> String { try String(contentsOf: fixture.ledger, encoding: .utf8) }
	private func publish(_ journal: Journal) throws -> URL {
		try journal.beginPublication()
		return try move()
	}
	private func move() throws -> URL {
		let runtime = fixture.parent.appendingPathComponent("Runtime")
		XCTAssertEqual(Darwin.rename(fixture.stageURL.path, runtime.path), 0)
		return runtime
	}

	// ==============================
	// ===== 1.1) Out of turn =====
	// ==============================

	/// A line added to the ledger and refused afterwards would make every later recovery refuse it whole.
	func testAStepOutOfItsTurnLeavesTheLedgerAsItWas() throws {
		let line = { (kind: String) in #"{"kind":"\#(kind)","path":"\#(self.fixture.stage)/receipt"}"# + "\n" }
		let record: (Journal) throws -> Void = { try self.fixture.record("late", in: $0) }
		let announce: (Journal) throws -> Void = { try $0.beginPublication() }
		let cases: [(String, [String], [(Journal) throws -> Void])] = [
			("announced", [], [record, announce, { try $0.retireUnpublished() }]),
			("a removal begun", ["retire-intent"], [record, announce]), ("a file removed", ["retire-intent", "retired"], [record, announce]),
		]
		for (name, kinds, steps) in cases {
			fixture = try OwnedRuntimeJournalFixture()
			var journal: Journal? = try fixture.begin()
			try fixture.makeFile("late")
			if kinds.isEmpty { try journal?.beginPublication() } else {
				journal = nil
				try fixture.writeLedger(try ledger() + kinds.map(line).joined())
				journal = try fixture.recover()
			}
			let before = try ledger()
			for (index, step) in steps.enumerated() {
				assertJournalRefuses(.cleanupPending, "\(name) \(index)") { try step(XCTUnwrap(journal)) }
				XCTAssertEqual(try ledger(), before, "\(name) \(index)")
			}
		}
	}

	func testAnInstallWithoutAStageAnnouncesNothing() throws {
		let journal = try Journal.fixtureCreate(parent: fixture.parent), before = try ledger()
		assertJournalRefuses(.cleanupPending) { try journal.beginPublication() }
		XCTAssertEqual(try ledger(), before)
	}

	func testARuntimeNobodyAnnouncedIsNotAcknowledged() throws {
		let journal = try fixture.begin()
		_ = try move()
		assertJournalRefuses(.cleanupPending) { try journal.fixtureFinishPublished() }
		XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.ledger.path))
	}

	func testEachRefusedRecordSaysWhichRuleItBroke() throws {
		let journal = try Journal.fixtureCreate(parent: fixture.parent)
		try fixture.makeFolder()
		let stage = Darwin.open(fixture.stageURL.path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(stage) }
		XCTAssertEqual(installCause { try journal.recordCreated(relative: "App", descriptor: stage) }, "source-journal-no-root-App")
		XCTAssertEqual(installCause { try journal.recordRoot(name: "Runtime", descriptor: stage) }, "source-journal-root-name")
		try journal.recordRoot(name: fixture.stage, descriptor: stage)
		XCTAssertEqual(installCause { try journal.recordRoot(name: fixture.stage, descriptor: stage) }, "source-journal-root-after-1")
		let length = fixture.stage.utf8.count + 3
		XCTAssertEqual(installCause { try journal.recordCreated(relative: "..", descriptor: stage) }, "source-journal-relative-\(length)-..")
	}

	// =================================
	// ===== 1.2) Names and rights =====
	// =================================

	/// A file nobody may write to is read back all the same, under any name.
	func testAReadOnlyFileWithAnOddNameIsPublishedAndRemovedLikeAnother() throws {
		for published in [true, false] {
			fixture = try OwnedRuntimeJournalFixture()
			let journal = try fixture.begin()
			try fixture.makeFile("App/what?", mode: 0o444)
			try fixture.record("App/what?", in: journal)
			if published {
				_ = try publish(journal)
				XCTAssertEqual(installCause { try journal.fixtureFinishPublished() }, "accepted")
			} else { XCTAssertEqual(installCause { try journal.retireUnpublished() }, "accepted") }
			XCTAssertEqual(try fixture.contents(), published ? ["Runtime"] : [])
		}
	}

	func testAFileThatCannotBeLookedAtIsNeitherRemovedNorSaidToBe() throws {
		let cases: [(String, mode_t, String)] = [("/receipt", 0, "/receipt"), ("/App", 0o600, "/App/main")]
		for (changed, mode, kept) in cases {
			fixture = try OwnedRuntimeJournalFixture()
			let journal = try fixture.begin(), path = fixture.stageURL.path + changed
			XCTAssertEqual(chmod(path, mode), 0)
			assertJournalRefuses(.cleanupPending, changed) { try journal.retireUnpublished() }
			XCTAssertFalse(try ledger().contains(#""retired","path":"\#(fixture.stage)\#(kept)""#), changed)
			let confirmed = try fixture.lines().filter { $0.contains(#""retired""#) && $0.contains((kept as NSString).lastPathComponent) }
			XCTAssertEqual(confirmed, [], changed)
			XCTAssertEqual(chmod(path, 0o755), 0)
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.stageURL.path + kept), changed)
		}
	}

	func testARefusedFileOrFolderIsClosedAgain() throws {
		var journal = try fixture.begin(), files = steadyOpenFileCount()
		XCTAssertEqual(chmod(fixture.stageURL.path + "/App", 0o777), 0)
		try fixture.makeFile("App/late")
		assertJournalRefuses(.mutated, "a record in a folder that changed") { try fixture.record("App/late", in: journal) }
		XCTAssertEqual(openFileCount(), files)
		for name in ["App/main", "receipt"] {
			fixture = try OwnedRuntimeJournalFixture()
			journal = try fixture.begin()
			let path = try publish(journal).path + "/" + name
			XCTAssertEqual(chmod(path, 0o666), 0)
			files = steadyOpenFileCount()
			assertJournalRefuses(.mutated, name) { try journal.fixtureFinishPublished() }
			XCTAssertEqual(openFileCount(), files, name)
		}
	}

	// =============================
	// ===== 1.3) The ledger =====
	// =============================

	private func assertRefused(_ text: String, _ expected: OwnedRuntimeInstallFailure = .cleanupPending, line: UInt = #line) throws {
		try fixture.writeLedger(text)
		assertJournalRefuses(expected, text, line: line) { _ = try fixture.recover() }
	}

	func testALedgerEndsWithItsLineAndNothingElse() throws {
		try assertRefused(header + " ")
		try assertRefused(header + "\n" + header + " ")
	}

	/// What another reader would forgive is refused here, before the values are read.
	func testAnotherSignInAnObjectsPlaceIsRefused() throws {
		try assertRefused(header.replacingOccurrences(of: "{", with: "[") + "\n")
		try assertRefused(header.replacingOccurrences(of: #""kind":"#, with: #""kind"="#) + "\n")
		try assertRefused(header.replacingOccurrences(of: ",", with: ";") + "\n")
	}

	func testAValueMayBeEmptyAndANumberEndsWithItsDigits() throws {
		try assertRefused(#"{"kind":"header-v2","leaf":""}"# + "\n", .principal)
		let created = { (inode: String) in
			#"{"kind":"created","path":"\#(self.fixture.stage)","device":1,"inode":\#(inode),"owner":3,"directory":true}"#
		}
		try assertRefused(header + "\n" + created("1:") + "\n")
		try fixture.writeLedger(header + "\n" + created("1") + "\n")
		XCTAssertNoThrow(try fixture.recover(), "the first file of a disk")
	}

	func testALedgerOthersMayReadOrRunIsRefusedForItsRights() throws {
		for mode in [0o644, 0o700, 0o4600] as [mode_t] {
			try fixture.writeLedger(header + "\n")
			XCTAssertEqual(chmod(fixture.ledger.path, mode), 0)
			assertJournalRefuses(.protection, String(mode, radix: 8)) { _ = try fixture.recover() }
		}
	}

	/// Some systems refuse to lock a pipe, the others refuse what it is: neither takes it for a ledger that changed.
	func testAPipeInTheLedgersPlaceIsNotALedger() throws {
		XCTAssertEqual(mkfifo(fixture.ledger.path, 0o600), 0)
		XCTAssertThrowsError(try fixture.recover()) {
			let failure = $0 as? OwnedRuntimeInstallFailure
			XCTAssertTrue(failure == .protection || failure == .cleanupPending, "\($0)")
		}
	}
}
#endif
