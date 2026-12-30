// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCorePlistCustodyFaultTests.swift

// ==============================================================================
// MODULE: Owned Runtime Plist Custody Fault Tests
// DESCRIPTION:
// The system refuses the service file's custody something at each of its steps: a
// descriptor, a byte, a folder. What is left on the disk and open is exact, and
// the trail a user sends tells one refusal from another.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCorePlistCustodyFaultTests: XCTestCase {
	private typealias Scene = OwnedRuntimeProvisionScene
	private typealias Custody = OwnedRuntimeCorePlistCustody
	private var scene: Scene!

	override func setUpWithError() throws { scene = try Scene() }
	override func tearDownWithError() throws { try scene?.remove(); scene = nil }
	private func renew() throws { try scene.remove(); scene = try Scene() }
	private func assertRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "", line: UInt = #line, _ body: () throws -> Void) {
		XCTAssertThrowsError(try body(), name, line: line) { XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line) }
	}

	// ============================
	// ===== 1.1) The folders =====
	// ============================

	func testAServicesFolderThatCannotBeSearchedIsNotTakenForEmpty() throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		XCTAssertEqual(chmod(scene.fixture.services.path, 0o400), 0)
		assertRefuses(.destination) { _ = try scene.open() }
		XCTAssertEqual(try scene.fixture.contents(scene.ledgers), [], "no debt was written")
	}

	func testAServiceFileThatCannotBeMadeIsRefused() throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		XCTAssertEqual(chmod(scene.fixture.services.path, 0o500), 0)
		let custody = try scene.open()
		assertRefuses(.copy) { try custody.prepare() }
		XCTAssertEqual(scene.disk(), "pending, none")
		XCTAssertTrue(custody.rollbackUnregistered())
	}

	/// The folder is gone from its descriptor: its answer « not a folder » is not « nothing by that name ».
	func testAFolderThatIsNoLongerOneHoldsNoProofOfAnAbsentFile() throws {
		let custody = try scene.open()
		replaceByPipe(try heldDescriptor("plistDirectory", of: custody))
		assertRefuses(.destination) { try custody.prepare() }
		XCTAssertFalse(custody.rollbackUnregistered())
		XCTAssertEqual(scene.disk(), "pending, none")
	}

	func testAFolderTheSystemWillNotSynchronizeLeavesDebt() throws {
		let custody = try scene.open()
		let folder = try heldDescriptor("plistDirectory", of: custody)
		scene.watch { _ in if self.scene.disk() == "owned, empty 600" { replaceByPipe(folder) } }
		assertRefuses(.cleanupPending) { try custody.prepare() }
		XCTAssertEqual(scene.disk(), "owned, whole 644")
	}

	func testALedgerTheSystemWillNotWriteHoldsNoHalfRecord() throws {
		let custody = try scene.open()
		var restore: (() -> Void)?
		defer { restore?() }
		scene.watch { _ in if restore == nil && self.scene.disk() == "pending, empty 600" { restore = refuseWrites() } }
		assertRefuses(.cleanupPending) { try custody.prepare() }
		XCTAssertNotNil(restore)
		XCTAssertEqual(scene.disk(), "empty, empty 600")
	}

	// ================================
	// ===== 1.2) The descriptors =====
	// ================================

	/// With one more file to open each time, every opening of the custody fails in turn.
	func testARefusalForWantOfFilesClosesOnlyItsOwn() throws {
		for adopt in [false, true] {
			try renew()
			if adopt { try scene.writePlist() }
			let before = steadyOpenFileCount(), output = Darwin.dup(STDOUT_FILENO)
			defer { Darwin.dup2(output, STDOUT_FILENO); Darwin.close(output) }
			var custody: Custody?, refused = 0
			while custody == nil && refused < 200 {
				custody = try withFilesLeft(refused) { try? self.scene.open(adopt: adopt) }
				guard custody == nil else { break }
				XCTAssertNotEqual(fcntl(STDOUT_FILENO, F_GETFD), -1, "standard output with \(refused) files left")
				XCTAssertNotEqual(fcntl(STDERR_FILENO, F_GETFD), -1, "standard error with \(refused) files left")
				XCTAssertEqual(openFileCount(), before + 1, "\(refused) files left")
				XCTAssertEqual(scene.disk(), adopt ? "none, whole 644" : "none, none", "\(refused) files left")
				refused += 1
			}
			XCTAssertGreaterThan(refused, 4)
			XCTAssertEqual(custody?.rollbackUnregistered(), true)
		}
	}

	/// Frees standard input's number at this question, so the next file opened takes it.
	private func freeInput(at moment: Int) { scene.watch { if $0 == moment { Darwin.close(STDIN_FILENO) } } }

	func testALedgerNumberedZeroIsHeldAndClosed() throws {
		for restart in [false, true] {
			try renew()
			if restart { do { _ = try scene.open() } }
			XCTAssertTrue(try withStandardInputToTake {
				freeInput(at: 2)
				let custody = try scene.open()
				XCTAssertEqual(try heldDescriptor("ledger", of: custody), 0)
				XCTAssertNoThrow(try custody.prepare())
				XCTAssertTrue(custody.rollbackUnregistered())
			}, "restarted \(restart)")
		}
	}

	func testALedgerNumberedZeroThatIsHeldElsewhereIsClosed() throws {
		let first = try scene.open()
		XCTAssertTrue(try withStandardInputToTake {
			freeInput(at: 2)
			assertRefuses(.cleanupPending) { _ = try scene.open() }
		})
		scene.watch()
		XCTAssertTrue(first.rollbackUnregistered(), "the first is as it was")
	}

	func testAServiceFileNumberedZeroIsHeldAndClosed() throws {
		XCTAssertTrue(try withStandardInputToTake {
			let custody = try scene.open()
			freeInput(at: 1)
			try custody.prepare()
			XCTAssertEqual(try heldDescriptor("file", of: custody), 0)
			XCTAssertTrue(custody.current())
			XCTAssertTrue(custody.rollbackUnregistered())
		})
	}

	func testAnAdoptedFileNumberedZeroIsHeldAndClosed() throws {
		for mode: mode_t in [0o644, 0o600] {
			try scene.writePlist(mode: mode)
			XCTAssertTrue(try withStandardInputToTake {
				freeInput(at: 2)
				guard mode == 0o644 else { return assertRefuses(.protection) { _ = try scene.open(adopt: true) } }
				let custody = try scene.open(adopt: true)
				XCTAssertEqual(try heldDescriptor("file", of: custody), 0)
				XCTAssertTrue(custody.rollbackUnregistered())
			}, String(mode, radix: 8))
		}
	}

	func testARemovalThatCouldNotCloseEverythingIsNotCalledDone() throws {
		let custody = try scene.open()
		try custody.prepare()
		let folder = try heldDescriptor("plistDirectory", of: custody)
		scene.watch { _ in if self.scene.disk() == "owned, none" { XCTAssertEqual(Darwin.close(folder), 0) } }
		XCTAssertFalse(custody.rollbackUnregistered())
		XCTAssertEqual(scene.disk(), "none, none")
	}

	// ==========================
	// ===== 1.3) The trail =====
	// ==========================

	/// The check that refused, as the trail names it.
	private func told(adopt: Bool = false, line: UInt = #line, _ prepare: () throws -> Void = {}) throws -> String {
		try prepare()
		return try XCTUnwrap(try refusals { XCTAssertThrowsError(try scene.open(adopt: adopt), line: line) }.last, line: line)
	}
	private func ledgerSaying(_ text: String) throws -> String {
		try told {
			try Data(text.utf8).write(to: scene.ledger)
			XCTAssertEqual(chmod(scene.ledger.path, 0o600), 0)
		}
	}

	func testTheTrailTellsWhyAFileIsNotAdopted() throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		let longer = try told(adopt: true) { try scene.writePlist(try scene.bytes + [10]) }
		let unreadable = try told(adopt: true) { try scene.writePlist(); XCTAssertEqual(chmod(scene.plist.path, 0), 0) }
		XCTAssertNotEqual(unreadable, longer)
		XCTAssertEqual(try scene.fixture.contents(scene.ledgers), [])
	}

	func testTheTrailTellsAFolderThatRefusesALedgerFromALedgerInUse() throws {
		try XCTSkipIf(getuid() == 0, "the system denies nothing to root")
		var inUse = ""
		do {
			let first = try scene.open()
			inUse = try told()
			XCTAssertTrue(first.rollbackUnregistered())
		}
		XCTAssertNotEqual(try told { XCTAssertEqual(chmod(scene.ledgers.path, 0o500), 0) }, inUse)
	}

	/// A ledger too short or too long to be one is told apart from one whose words are wrong, and that from one
	/// that names another file.
	func testTheTrailTellsWhatIsWrongWithALedger() throws {
		do { try scene.open().prepare() }
		let owned = try String(contentsOf: scene.ledger, encoding: .utf8), parts = owned.dropLast().components(separatedBy: "|")
		func with(_ index: Int, _ value: String) -> String {
			var changed = parts
			changed[index] = value
			return changed.joined(separator: "|") + "\n"
		}
		let size = try ledgerSaying(""), words = try ledgerSaying("malformed\n"), other = try ledgerSaying(with(4, parts[4] + "1"))
		XCTAssertEqual(Set([size, words, other]).count, 3)
		XCTAssertEqual(try ledgerSaying(String(repeating: "x", count: 257)), size)
		XCTAssertEqual(try ledgerSaying(String(repeating: "x", count: 256)), words)
		XCTAssertEqual(try ledgerSaying("x"), words)
		XCTAssertEqual(try ledgerSaying(with(4, "0")), words, "no file has the number 0")
		XCTAssertEqual(try ledgerSaying(owned.dropLast() + "x"), words, "a line that does not end")
		XCTAssertEqual(try ledgerSaying(with(4, "1")), other)
		XCTAssertEqual(try ledgerSaying(with(4, parts[4] + "0")), other, "a number with a zero is a number")
		XCTAssertEqual(try ledgerSaying(with(3, parts[3] + "0")), other)
		XCTAssertEqual(Darwin.rename(scene.plist.path, scene.plist.path + "-old"), 0)
		XCTAssertNotEqual(try ledgerSaying(owned), other, "no file at all")
	}
}
#endif
