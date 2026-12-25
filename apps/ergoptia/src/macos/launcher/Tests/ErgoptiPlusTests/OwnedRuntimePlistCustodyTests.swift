// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimePlistCustodyTests.swift

// ==============================================================================
// MODULE: Owned Runtime Plist Custody Tests
// DESCRIPTION:
// Installs a service file in a temporary folder, restarts at each step and
// changes the file or its ledger from outside: a rollback removes only the very
// file this custody created, and gives an adopted one back as it was.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimePlistCustodyTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Custody = OwnedRuntimeCorePlistCustody
	private let bytes = Data("<plist>exact</plist>\n".utf8)
	private var parent: URL!
	private var plist: String { parent.path + "/" + Custody.Job.core.name }
	private var ledger: String { parent.path + "/.runtime-service-journal" }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	/// Starts each case of a table in a folder of its own.
	private func renew() throws {
		try FileManager.default.removeItem(at: parent)
		parent = try OwnedRuntimeFixtureDirectory.create()
	}

	private func open(adopt: Bool = false, job: Custody.Job = .core) throws -> Custody {
		try Custody.fixtureOpen(job: job, parent: parent, bytes: bytes, adoptExisting: adopt)
	}

	private func write(_ path: String, _ data: Data, mode: mode_t) throws {
		try data.write(to: URL(fileURLWithPath: path))
		XCTAssertEqual(chmod(path, mode), 0)
	}

	private func text(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }
	private func mode(_ path: String) -> mode_t? {
		var attributes = stat()
		return lstat(path, &attributes) == 0 ? attributes.st_mode & 0o7777 : nil
	}

	/// The ledger line that names the plist now on disk.
	private func line(_ state: String, tag: String = "CORE_PLIST", at path: String? = nil) -> String {
		var attributes = stat()
		XCTAssertEqual(lstat(path ?? plist, &attributes), 0)
		let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
		return "\(tag)|1|\(state)|\(UInt64(bitPattern: Int64(attributes.st_dev)))|\(attributes.st_ino)|\(digest)\n"
	}

	private func assertRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "", line: UInt = #line,
							   _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
		}
	}

	func testANewServiceFileIsAnnouncedWrittenThenRemovedOnRollback() throws {
		let descriptor = OwnedRuntimeJournalFixture.nextDescriptor()
		do {
			let custody = try open()
			XCTAssertEqual(text(ledger), "CORE_PLIST|1|pending\n")
			XCTAssertEqual(mode(ledger), 0o600)
			XCTAssertNil(mode(plist))
			XCTAssertFalse(custody.current(), "nothing is installed yet")
			try custody.prepare()
			XCTAssertEqual(text(plist), String(decoding: bytes, as: UTF8.self))
			XCTAssertEqual(mode(plist), 0o644)
			XCTAssertEqual(text(ledger), line("owned"))
			XCTAssertTrue(custody.current())
			XCTAssertNoThrow(try custody.prepare(), "preparing twice checks the same file")
			XCTAssertTrue(custody.rollbackUnregistered())
			XCTAssertFalse(custody.current())
			XCTAssertFalse(custody.rollbackUnregistered(), "the custody is over")
			assertRefuses(.cleanupPending) { try custody.prepare() }
		}
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path), [])
		XCTAssertEqual(OwnedRuntimeJournalFixture.nextDescriptor(), descriptor, "nothing stays open")
	}

	func testARestartContinuesFromTheLedger() throws {
		do { _ = try open() }
		do { try open().prepare() }
		XCTAssertEqual(text(ledger), line("owned"))
		let descriptor = OwnedRuntimeJournalFixture.nextDescriptor()
		do {
			let custody = try open()
			XCTAssertTrue(custody.current())
			XCTAssertTrue(custody.rollbackUnregistered())
		}
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path), [])
		XCTAssertEqual(OwnedRuntimeJournalFixture.nextDescriptor(), descriptor)
	}

	func testAFileThatAppearedBeforeOursIsNeverReplacedNorRemoved() throws {
		let custody = try open()
		try write(plist, Data("foreign".utf8), mode: 0o644)
		assertRefuses(.destination) { try custody.prepare() }
		XCTAssertFalse(custody.rollbackUnregistered())
		XCTAssertEqual(text(plist), "foreign")
		XCTAssertEqual(text(ledger), "CORE_PLIST|1|pending\n")
	}

	func testOneCustodyHoldsTheLedgerAtATime() throws {
		let first = try open()
		assertRefuses(.cleanupPending) { _ = try open() }
		XCTAssertTrue(first.rollbackUnregistered())
		XCTAssertNoThrow(try open())
	}

	func testAChangedServiceFileIsNoLongerOursToRemove() throws {
		let changes: [(String, (String) throws -> Void)] = [
			("other bytes", { try self.write($0, Data("<plist>other</plist>\n".utf8), mode: 0o644) }),
			("longer", { try self.write($0, self.bytes + [10], mode: 0o644) }),
			("another mode", { XCTAssertEqual(chmod($0, 0o664), 0) }),
			("a second name", { XCTAssertEqual(link($0, $0 + "-copy"), 0) }),
			("replaced", {
				XCTAssertEqual(rename($0, $0 + "-old"), 0)
				try self.write($0, self.bytes, mode: 0o644)
			}),
		]
		for (name, change) in changes {
			try renew()
			var custody: Custody? = try open()
			try custody?.prepare()
			try change(plist)
			XCTAssertEqual(custody?.current(), false, name)
			XCTAssertEqual(custody?.rollbackUnregistered(), false, name)
			custody = nil
			// The same change is refused after a restart, which reads the file again.
			XCTAssertNotEqual((try? open())?.rollbackUnregistered(), true, name)
			XCTAssertNotNil(mode(plist), name)
			XCTAssertNotNil(mode(ledger), name)
		}
	}

	func testAChangedLedgerStopsTheCustody() throws {
		let changes: [(String, OwnedRuntimeInstallFailure, (String) throws -> Void)] = [
			("other bytes", .cleanupPending, { try self.write($0, Data("CORE_PLIST|1|pendinG\n".utf8), mode: 0o600) }),
			("longer", .cleanupPending, { try self.write($0, Data("CORE_PLIST|1|pending\n\n".utf8), mode: 0o600) }),
			("another mode", .protection, { XCTAssertEqual(chmod($0, 0o644), 0) }),
			("a second name", .protection, { XCTAssertEqual(link($0, $0 + "-copy"), 0) }),
			("removed", .cleanupPending, { XCTAssertEqual(unlink($0), 0) }),
			("replaced", .cleanupPending, {
				XCTAssertEqual(rename($0, $0 + "-old"), 0)
				try self.write($0, Data("CORE_PLIST|1|pending\n".utf8), mode: 0o600)
			}),
		]
		for (name, expected, change) in changes {
			try renew()
			let custody = try open()
			try change(ledger)
			assertRefuses(expected, name) { try custody.prepare() }
			XCTAssertFalse(custody.rollbackUnregistered(), name)
			XCTAssertNil(mode(plist), name)
		}
	}

	/// Every refused line differs from the accepted one by a single field.
	func testARestartRefusesALedgerThatDoesNotNameThisFile() throws {
		do { try open().prepare() }
		let owned = line("owned"), parts = owned.dropLast().components(separatedBy: "|")
		let with = { (index: Int, value: String) -> String in
			var changed = parts
			changed[index] = value
			return changed.joined(separator: "|") + "\n"
		}
		let descriptor = OwnedRuntimeJournalFixture.nextDescriptor()
		let refused = ["", "\n", String(owned.dropLast()), owned + "\n", owned.dropLast() + "|\n", with(0, "VHID_PLIST"),
			with(1, "2"), with(2, "pending"), with(2, "owneD"), with(3, "0" + parts[3]), with(3, "+" + parts[3]),
			with(3, parts[3] + "1"), with(3, ""), with(3, "x"), with(4, "0"), with(4, "0" + parts[4]), with(4, "+" + parts[4]),
			with(4, parts[4] + "1"), with(4, ""), with(4, parts[4] + ":"), with(5, String(parts[5].dropLast()) + "g"),
			with(5, parts[5] + "\0"), "CORE_PLIST|1|pending", "VHID_PLIST|1|pending\n",
			owned + String(repeating: " ", count: 256)]
		for text in refused {
			try write(ledger, Data(text.utf8), mode: 0o600)
			assertRefuses(.cleanupPending, text.debugDescription) { _ = try open() }
		}
		XCTAssertEqual(OwnedRuntimeJournalFixture.nextDescriptor(), descriptor, "a refusal closes what it opened")
		try write(ledger, Data(owned.utf8), mode: 0o644)
		assertRefuses(.protection, "readable by others") { _ = try open() }
		try write(ledger, Data(owned.utf8), mode: 0o600)
		XCTAssertTrue(try open().rollbackUnregistered())
	}

	func testARestartRefusesAServiceFileThatIsGoneOrIsALink() throws {
		do { try open().prepare() }
		XCTAssertEqual(rename(plist, plist + "-old"), 0)
		assertRefuses(.cleanupPending, "gone") { _ = try open() }
		XCTAssertEqual(symlink(plist + "-old", plist), 0)
		assertRefuses(.cleanupPending, "a link") { _ = try open() }
		XCTAssertNotNil(mode(plist + "-old"))
	}

	// MARK: - Adoption by a service repair

	func testARepairAdoptsTheExactFileAndGivesItBack() throws {
		for restart in [false, true] {
			try renew()
			try write(plist, bytes, mode: 0o644)
			let adopted = line("adopted")
			var custody: Custody? = try open(adopt: true)
			XCTAssertEqual(text(ledger), adopted)
			XCTAssertNoThrow(try custody?.prepare())
			if restart {
				custody = nil
				custody = try open()
			}
			XCTAssertEqual(custody?.current(), true)
			XCTAssertEqual(custody?.rollbackUnregistered(), true)
			XCTAssertEqual(text(plist), String(decoding: bytes, as: UTF8.self))
			XCTAssertNil(mode(ledger))
		}
	}

	func testARepairAdoptsNothingElseAndLeavesNoTrace() throws {
		let exact = { try self.write(self.plist, self.bytes, mode: 0o644) }
		let cases: [(String, Bool, OwnedRuntimeInstallFailure, () throws -> Void)] = [
			("a first install", false, .destination, exact),
			("other bytes", true, .destination, { try self.write(self.plist, Data("<plist>other</plist>\n".utf8), mode: 0o644) }),
			("longer", true, .destination, { try self.write(self.plist, self.bytes + [10], mode: 0o644) }),
			("another mode", true, .protection, { try self.write(self.plist, self.bytes, mode: 0o600) }),
			("a second name", true, .protection, {
				try exact()
				XCTAssertEqual(link(self.plist, self.plist + "-copy"), 0)
			}),
			("a link", true, .destination, {
				try self.write(self.plist + "-old", self.bytes, mode: 0o644)
				XCTAssertEqual(symlink(self.plist + "-old", self.plist), 0)
			}),
		]
		for (name, adopt, expected, make) in cases {
			try renew()
			try make()
			let descriptor = OwnedRuntimeJournalFixture.nextDescriptor()
			assertRefuses(expected, name) { _ = try open(adopt: adopt) }
			XCTAssertNil(mode(ledger), name)
			XCTAssertNotNil(mode(plist), name)
			XCTAssertEqual(OwnedRuntimeJournalFixture.nextDescriptor(), descriptor, name)
		}
	}

	func testARepairInstallsAnAbsentFileAsANewOne() throws {
		let custody = try open(adopt: true)
		try custody.prepare()
		XCTAssertEqual(text(ledger), line("owned"))
		XCTAssertTrue(custody.rollbackUnregistered())
		XCTAssertNil(mode(plist))
	}

	// MARK: - The virtual keyboard's service

	func testTheVirtualKeyboardServiceKeepsItsOwnLedgerAndCommitsOnceLoaded() throws {
		let loaded = { (status: Int32) in OwnedRuntimeCoreLaunchctl.Observation(status: status, bytes: Data()) }
		let core = try open(), custody = try open(job: .virtualHID)
		try core.prepare()
		try custody.prepare()
		let path = parent.path + "/" + Custody.Job.virtualHID.name
		XCTAssertNotEqual(path, plist)
		XCTAssertEqual(text(parent.path + "/.runtime-vhid-service-journal"), line("owned", tag: "VHID_PLIST", at: path))
		XCTAssertFalse(core.commitLoaded(loaded(0)), "the core commits by its own observation")
		XCTAssertFalse(custody.commitLoaded(loaded(113)), "launchd does not know the service")
		XCTAssertTrue(custody.commitLoaded(loaded(0)))
		XCTAssertNil(mode(parent.path + "/.runtime-vhid-service-journal"))
		XCTAssertEqual(mode(path), 0o644, "a committed file stays")
		XCTAssertFalse(custody.commitLoaded(loaded(0)))
		XCTAssertTrue(core.rollbackUnregistered())
	}
#endif
}
