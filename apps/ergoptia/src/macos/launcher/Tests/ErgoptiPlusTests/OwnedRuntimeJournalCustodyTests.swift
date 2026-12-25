// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeJournalCustodyTests.swift

// ==============================================================================
// MODULE: Owned Runtime Journal Custody Tests
// DESCRIPTION:
// Runs real installs in a temporary folder, stops them at every step, and
// changes one file behind the journal's back: a recovery removes exactly what
// was recorded, and refuses anything it did not create.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeJournalCustodyTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private var fixture: OwnedRuntimeJournalFixture!

	override func setUpWithError() throws { fixture = try OwnedRuntimeJournalFixture() }
	override func tearDown() { fixture = nil }

	private func kinds() throws -> [String] {
		try fixture.lines().map {
			let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])
			let path = (fields["path"] as? String)?.replacingOccurrences(of: fixture.stage, with: "S")
			return [fields["kind"] as? String, path].compactMap { $0 }.joined(separator: " ")
		}
	}

	private func publish(_ journal: OwnedRuntimeInstallJournal) throws -> URL {
		try journal.beginPublication()
		let runtime = fixture.parent.appendingPathComponent("Runtime")
		try FileManager.default.moveItem(at: fixture.stageURL, to: runtime)
		return runtime
	}

	func testAnInterruptedInstallIsRemovedFromItsLastEntryToItsFirst() throws {
		let descriptor = OwnedRuntimeJournalFixture.nextDescriptor()
		do {
			let journal = try fixture.begin()
			XCTAssertEqual(try kinds(), ["header-v2", "created S", "created S/App", "created S/App/main", "created S/receipt"])
			let copy = fixture.parent.appendingPathComponent("copy")
			XCTAssertEqual(link(fixture.ledger.path, copy.path), 0)
			XCTAssertEqual(unlink(copy.path), 0)
			try journal.retireUnpublished()
			assertJournalRefuses(.cleanupPending, "a finished journal is over") { try journal.retireUnpublished() }
			assertJournalRefuses(.cleanupPending) { try journal.beginPublication() }
		}
		XCTAssertEqual(try fixture.contents(), [])
		XCTAssertEqual(OwnedRuntimeJournalFixture.nextDescriptor(), descriptor, "nothing stays open")
	}

	/// The ledger is read back as a helper stopped after each of its lines would leave it.
	func testARecoveryEndsAnInstallStoppedAfterAnyLine() throws {
		let entries = ["receipt", "App/main", "App", ""]
		for stop in 0...entries.count * 2 {
			// A removal comes between the two lines that announce and confirm it.
			for removed in Set([stop / 2, (stop + 1) / 2]) {
				let fixture = try OwnedRuntimeJournalFixture()
				// The journal ends here, and frees its ledger as the helper's exit would.
				do { _ = try fixture.begin() }
				let steps = entries.flatMap { entry in
					["retire-intent", "retired"].map {
						#"{"kind":"\#($0)","path":"\#(entry.isEmpty ? fixture.stage : fixture.stage + "/" + entry)"}"#
					}
				}
				for entry in entries.prefix(removed) {
					try FileManager.default.removeItem(at: fixture.stageURL.appendingPathComponent(entry))
				}
				let lines = try fixture.lines() + steps.prefix(stop)
				try fixture.writeLedger(lines.map { $0 + "\n" }.joined())
				try fixture.recover().retireUnpublished()
				XCTAssertEqual(try fixture.contents(), [], "\(stop) lines, \(removed) removed")
			}
		}
	}

	func testOneInstallHoldsTheLedgerAtATime() throws {
		let journal = try fixture.begin()
		assertJournalRefuses(.cleanupPending, "held") { _ = try fixture.recover() }
		assertJournalRefuses(.cleanupPending, "present") {
			_ = try OwnedRuntimeInstallJournal.fixtureCreate(parent: fixture.parent)
		}
		try journal.retireUnpublished()
	}

	func testALedgerThatIsNotAPrivatePlainFileIsRefused() throws {
		let text = #"{"kind":"header-v2","leaf":"fixture-only"}"# + "\n", other = fixture.parent.appendingPathComponent("other")
		let descriptor = OwnedRuntimeJournalFixture.nextDescriptor()
		for mode in [0o644, 0o700, 0o400] as [mode_t] {
			try fixture.writeLedger(text)
			XCTAssertEqual(chmod(fixture.ledger.path, mode), 0)
			XCTAssertThrowsError(try fixture.recover(), String(mode, radix: 8))
			XCTAssertEqual(chmod(fixture.ledger.path, 0o600), 0)
		}
		XCTAssertEqual(link(fixture.ledger.path, other.path), 0)
		assertJournalRefuses(.protection, "a second name") { _ = try fixture.recover() }
		XCTAssertEqual(unlink(fixture.ledger.path), 0)
		XCTAssertEqual(symlink(other.path, fixture.ledger.path), 0)
		assertJournalRefuses(.cleanupPending, "a link") { _ = try fixture.recover() }
		XCTAssertEqual(unlink(fixture.ledger.path), 0)
		assertJournalRefuses(.cleanupPending, "absent") { _ = try fixture.recover() }
		XCTAssertEqual(OwnedRuntimeJournalFixture.nextDescriptor(), descriptor, "a refusal closes what it opened")
	}

	func testAJournalChangedUnderItsOwnerRefusesEveryStep() throws {
		let changes: [(String, (OwnedRuntimeJournalFixture) throws -> Void)] = [
			("a second name", { XCTAssertEqual(link($0.ledger.path, $0.ledger.path + "-copy"), 0) }),
			("another mode", { XCTAssertEqual(chmod($0.ledger.path, 0o640), 0) }),
			("removed", { XCTAssertEqual(unlink($0.ledger.path), 0) }),
			("replaced", {
				let text = try String(contentsOf: $0.ledger, encoding: .utf8)
				XCTAssertEqual(rename($0.ledger.path, $0.ledger.path + "-old"), 0)
				try $0.writeLedger(text)
			}),
		]
		for (name, change) in changes {
			let fixture = try OwnedRuntimeJournalFixture()
			let journal = try fixture.begin()
			try change(fixture)
			assertJournalRefuses(.mutated, name) { try journal.retireUnpublished() }
			assertJournalRefuses(.mutated, name) { try journal.beginPublication() }
			try fixture.makeFile("late")
			assertJournalRefuses(.mutated, name) { try fixture.record("late", in: journal) }
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.stageURL.path + "/receipt"), name)
		}
	}

	func testARecordIsRefusedForWhatWasNotJustCreated() throws {
		let journal = try OwnedRuntimeInstallJournal.fixtureCreate(parent: fixture.parent)
		try fixture.makeFolder()
		let stage = Darwin.open(fixture.stageURL.path, O_RDONLY)
		defer { Darwin.close(stage) }
		assertJournalRefuses(.source, "no root yet") { try journal.recordCreated(relative: "a", descriptor: stage) }
		assertJournalRefuses(.source, "not a stage") { try journal.recordRoot(name: "Runtime", descriptor: stage) }
		try journal.recordRoot(name: fixture.stage, descriptor: stage)
		assertJournalRefuses(.source, "a second root") { try journal.recordRoot(name: fixture.stage, descriptor: stage) }
		for relative in ["", "..", "a/../b", "/a"] {
			assertJournalRefuses(.source, relative) { try journal.recordCreated(relative: relative, descriptor: stage) }
		}
		try fixture.makeFile("a")
		assertJournalRefuses(.mutated, "another file's descriptor") { try journal.recordCreated(relative: "a", descriptor: stage) }
		try fixture.record("a", in: journal)
		assertJournalRefuses(.cleanupPending, "twice") { try fixture.record("a", in: journal) }
		try fixture.makeFile("shared", mode: 0o666)
		assertJournalRefuses(.protection, "writable by others") { try fixture.record("shared", in: journal) }
		XCTAssertEqual(try kinds(), ["header-v2", "created S", "created S/a"])
	}

	func testAFileChangedAfterItsRecordIsNeverRemoved() throws {
		let changes: [(String, (URL) throws -> Void)] = [
			("replaced", {
				XCTAssertEqual(rename($0.path, $0.path + "-old"), 0)
				try Data("user".utf8).write(to: $0)
			}),
			("a second name", { XCTAssertEqual(link($0.path, $0.path + "-copy"), 0) }),
			("writable by others", { XCTAssertEqual(chmod($0.path, 0o646), 0) }),
			("a link", {
				XCTAssertEqual(rename($0.path, $0.path + "-old"), 0)
				XCTAssertEqual(symlink($0.path + "-old", $0.path), 0)
			}),
		]
		for (name, change) in changes {
			let fixture = try OwnedRuntimeJournalFixture()
			let journal = try fixture.begin(), file = fixture.stageURL.appendingPathComponent("receipt")
			try change(file)
			assertJournalRefuses(.mutated, name) { try journal.retireUnpublished() }
			var attributes = stat()
			XCTAssertEqual(lstat(file.path, &attributes), 0, name)
		}
	}

	func testAFileNobodyRecordedKeepsItsFolder() throws {
		let journal = try fixture.begin()
		try fixture.makeFile("App/foreign")
		assertJournalRefuses(.cleanupPending) { try journal.retireUnpublished() }
		XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.stageURL.path + "/App/foreign"))
	}

	func testAFolderSwappedForALinkIsNotEntered() throws {
		let journal = try fixture.begin(), folder = fixture.stageURL.appendingPathComponent("App")
		let moved = fixture.parent.appendingPathComponent("elsewhere")
		XCTAssertEqual(rename(folder.path, moved.path), 0)
		XCTAssertEqual(symlink(moved.path, folder.path), 0)
		assertJournalRefuses(.cleanupPending) { try journal.retireUnpublished() }
		XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path + "/main"))
	}

	// MARK: - Publication

	func testAPublishedInstallKeepsItsFilesAndEndsItsJournal() throws {
		let descriptor = OwnedRuntimeJournalFixture.nextDescriptor()
		do {
			let journal = try fixture.begin()
			assertJournalRefuses(.cleanupPending, "not announced") { try journal.fixtureFinishPublished() }
			let runtime = try publish(journal)
			assertJournalRefuses(.cleanupPending, "published files are never rolled back") { try journal.retireUnpublished() }
			assertJournalRefuses(.principal, "only the protected helper") { try journal.finishPublished() }
			try journal.fixtureFinishPublished()
			XCTAssertEqual(try String(contentsOf: runtime.appendingPathComponent("App/main"), encoding: .utf8), "App/main")
			assertJournalRefuses(.cleanupPending, "once") { try journal.fixtureFinishPublished() }
		}
		XCTAssertEqual(try fixture.contents(), ["Runtime"])
		XCTAssertEqual(OwnedRuntimeJournalFixture.nextDescriptor(), descriptor)
	}

	func testAPublicationIsNotAcknowledgedForOtherFiles() throws {
		let changes: [(String, OwnedRuntimeInstallFailure, (URL) throws -> Void)] = [
			("absent", .cleanupPending, { try FileManager.default.removeItem(at: $0) }),
			("a file is gone", .cleanupPending, { try FileManager.default.removeItem(at: $0.appendingPathComponent("App/main")) }),
			("a file was rewritten", .mutated, {
				XCTAssertEqual(rename($0.path + "/App/main", $0.path + "-main"), 0)
				try Data("other".utf8).write(to: $0.appendingPathComponent("App/main"))
			}),
			("the folder was replaced", .mutated, {
				XCTAssertEqual(rename($0.path, $0.path + "-old"), 0)
				try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: false)
			}),
		]
		for (name, expected, change) in changes {
			let fixture = try OwnedRuntimeJournalFixture()
			let journal = try fixture.begin()
			self.fixture = fixture
			try change(try publish(journal))
			assertJournalRefuses(expected, name) { try journal.fixtureFinishPublished() }
			XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.ledger.path), name)
		}
	}

	func testAStageStillPresentIsNotPublished() throws {
		let journal = try fixture.begin()
		try journal.beginPublication()
		assertJournalRefuses(.cleanupPending) { try journal.fixtureFinishPublished() }
		assertJournalRefuses(.cleanupPending, "announced twice") { try journal.beginPublication() }
		try fixture.makeFile("late")
		assertJournalRefuses(.cleanupPending, "nothing is added after the announcement") {
			try fixture.record("late", in: journal)
		}
	}

	func testAnEmptyInstallHasNothingToPublish() throws {
		let journal = try OwnedRuntimeInstallJournal.fixtureCreate(parent: fixture.parent)
		assertJournalRefuses(.cleanupPending) { try journal.beginPublication() }
	}

	/// The ledger never outgrows what a recovery reads: the record that would is refused before it is written.
	func testTheLedgerStopsAtTheSizeARecoveryReads() throws {
		try fixture.makeFolder()
		var attributes = stat()
		XCTAssertEqual(lstat(fixture.stageURL.path, &attributes), 0)
		let record = #"{"kind":"created","path":"\#(fixture.stage)","device":\#(UInt32(truncatingIfNeeded: attributes.st_dev)),"#
			+ #""inode":\#(attributes.st_ino),"owner":\#(attributes.st_uid),"directory":true}"# + "\n"
		let header = #"{"kind":"header-v2","leaf":"fixture-only"}"# + "\n"
		for spare in [0, -1] {
			let padding = 1_048_576 - record.utf8.count - header.utf8.count - spare
			try fixture.writeLedger(String(repeating: " ", count: padding) + header)
			let journal = try fixture.recover()
			if spare == 0 {
				XCTAssertNoThrow(try fixture.recordRoot(in: journal))
				XCTAssertEqual(try Data(contentsOf: fixture.ledger).count, 1_048_576)
			} else {
				assertJournalRefuses(.cleanupPending) { try fixture.recordRoot(in: journal) }
			}
		}
	}
#endif
}
