// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeCorePlistCustodySystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime Core Plist Custody System Tests
// DESCRIPTION:
// The service file and its ledger when the system answers otherwise: a disk that
// keeps nothing, a number that will not close, and another program that acts just
// between two looks of the helper.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeCorePlistCustodySystemTests: XCTestCase {
	private typealias Custody = OwnedRuntimeCorePlistCustody
	private typealias Rules = OwnedRuntimeSystemRules
	private let bytes = Data("<plist>exact</plist>\n".utf8), job = Custody.Job.core
	private var root: URL!

	override func setUpWithError() throws { root = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let root { try FileManager.default.removeItem(at: root) }; root = nil }

	/// A new folder, with the exact service file when a repair is to find it.
	private func folder(adopt: Bool = false) throws -> URL {
		let folder = root.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		if adopt { try write(bytes, to: folder.appendingPathComponent(job.name), mode: 0o644) }
		return folder
	}
	private func write(_ data: Data, to file: URL, mode: mode_t) throws {
		try data.write(to: file)
		guard chmod(file.path, mode) == 0 else { throw POSIXError(.EPERM) }
	}
	private func open(_ folder: URL, adopt: Bool = false) throws -> Custody { try Custody.fixtureOpen(parent: folder, bytes: bytes, adoptExisting: adopt) }
	private func works(_ body: () throws -> Void) -> Bool { do { try body(); return true } catch { return false } }

	// ==========================
	// ===== 1.1) The disk =====
	// ==========================

	func testNothingTheDiskDidNotKeepIsTakenForDone() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fsync, .ftruncate, .fchmod])
			for adopt in [false, true] {
				try rules.everyFailure(of: .fsync, "a ledger, adopting \(adopt)", calls: 2) {
					let place = try folder(adopt: adopt)
					return { self.works { _ = try self.open(place, adopt: adopt) } }
				}
				try rules.everyFailure(of: .ftruncate, "an empty ledger, adopting \(adopt)", calls: 1) {
					let place = try folder(adopt: adopt)
					return { self.works { _ = try self.open(place, adopt: adopt) } }
				}
			}
			// The ledger that names it, the file, then its folder's list.
			for (call, calls) in [(SystemCall.fsync, 3), (.ftruncate, 1), (.fchmod, 1)] {
				try rules.everyFailure(of: call, "a service file, \(call)", calls: calls) {
					let custody = try open(try folder())
					return { self.works { try custody.prepare() } }
				}
			}
			try rules.everyFailure(of: .fsync, "a removal", calls: 2) {
				let custody = try open(try folder())
				try custody.prepare()
				return custody.rollbackUnregistered
			}
		}
	}

	/// The ledger is gone, though the disk did not say so: this custody is over, and asks nothing more.
	func testACustodyWithoutItsLedgerIsOver() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = try OwnedRuntimeProvisionScene()
			defer { room.check(self.works(scene.remove), "removed") }
			let rules = Rules(room, [.fsync]), custody = try scene.open()
			try custody.prepare()
			// The service file's folder first, then the ledger's.
			_ = rules.run(.fsync, failingAt: 1) { room.check(!custody.rollbackUnregistered(), "not done") }
			room.equal(scene.disk(), "none, none", "the disk")
			scene.watch()
			room.equal(room.refusal { try custody.prepare() } as? OwnedRuntimeInstallFailure, .cleanupPending, "over")
			room.equal(scene.questions, 0, "questions asked for it")
		}
	}

	/// An access list that cannot be read is not the absence of one.
	func testAFileWhoseAccessListCannotBeReadIsNotHeld() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.fcntl]), custody = try open(try folder())
			try custody.prepare()
			for name in ["ledger", "file"] {
				let number = Int(try heldDescriptor(name, of: custody))
				// The list is asked for by the file's number, which this system looks at first.
				rules.rule = { _, arguments in arguments[0] == number && Int32(arguments[1]) == F_GETFD ? .fails(EIO) : .usual }
				room.check(!custody.current(), "the \(name)'s list is unknown")
				rules.rule = { _, _ in .usual }
				room.check(custody.current(), "the \(name) has none")
			}
		}
	}

	/// Each folder of the custody holds its own numbers, and each is owed a farewell.
	func testNoRemovalIsDoneWhileANumberIsNotClosed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let place = try folder(), before = steadyOpenFileCount(), held = try open(place)
			try held.prepare()
			let numbers = openFileCount() - before
			room.check(held.rollbackUnregistered(), "removed")
			let rules = Rules(room, [.close])
			try rules.everyFailure(of: .close, "a removal", calls: numbers) {
				let custody = try open(try folder())
				try custody.prepare()
				return custody.rollbackUnregistered
			}
		}
	}

	// =================================
	// ===== 1.2) Between two looks =====
	// =================================

	func testAFileExchangedWhileItIsAdoptedIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.openat, .fstat])
			for volume in [false, true] {
				let place = try folder(adopt: true), copy = try folder(adopt: true).appendingPathComponent(job.name)
				let file = place.appendingPathComponent(job.name)
				var opened = false
				rules.rule = { [job] call, arguments in
					if call == .openat && Rules.name(arguments) == job.name && !opened {
						opened = true
						if !volume { Darwin.rename(copy.path, file.path) }
					} else if call == .fstat && opened && volume { return Rules.onAnotherVolume(arguments) }
					return .usual
				}
				let refusal = room.refusal { try open(place, adopt: true) } as? OwnedRuntimeInstallFailure
				rules.rule = { _, _ in .usual }
				room.check(opened, "the file was opened")
				room.equal(refusal, .destination, volume ? "of another volume" : "of another number")
				room.equal(try FileManager.default.contentsOfDirectory(atPath: place.path), [job.name], "no debt was written")
			}
		}
	}

	/// Another install writes its ledger after this one looked for it: that debt is not this one's.
	func testALedgerThatAppearsDuringAnAdoptionIsAnothers() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let rules = Rules(room, [.openat]), place = try folder(adopt: true), ledger = place.appendingPathComponent(job.ledgerName)
			var appeared = false
			rules.rule = { [job] _, arguments in
				guard !appeared, Rules.name(arguments) == job.ledgerName else { return .usual }
				appeared = true
				room.check(self.works { try self.write(job.pending, to: ledger, mode: 0o600) }, "the other's ledger")
				return .usual
			}
			room.equal(room.refusal { try open(place, adopt: true) } as? OwnedRuntimeInstallFailure, .cleanupPending, "refused")
			room.check(appeared, "it appeared")
			room.equal(try Data(contentsOf: ledger), job.pending, "the other's ledger is as it was")
		}
	}

	/// Another thread gives number 0 back just before the file named by the ledger is opened.
	func testAFileNumberedZeroIsTakenUpAgain() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let place = try folder()
			do { try open(place).prepare() }
			let rules = Rules(room, [.openat])
			var freed = false
			rules.rule = { [job] _, arguments in
				if !freed && Rules.name(arguments) == job.name { freed = Darwin.close(STDIN_FILENO) == 0 }
				return .usual
			}
			let custody = try open(place)
			room.check(freed, "number 0 was free")
			room.equal(try heldDescriptor("file", of: custody), 0, "the file's number")
			room.check(custody.current(), "it is held")
			room.check(custody.rollbackUnregistered(), "and removed")
		}
	}
}
#endif
