// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallAdministratorTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Administrator Tests
// DESCRIPTION:
// The trees, the stage and the ledger of an install in the hands of a real root:
// what belongs to somebody else is refused, a folder everyone may write to too,
// and so is a file of another volume that carries the very same number.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

#if os(Linux)
@_silgen_name("mount") private func mounted(_ source: UnsafePointer<CChar>, _ place: UnsafePointer<CChar>, _ kind: UnsafePointer<CChar>?,
	_ flags: UInt, _ data: UnsafeRawPointer?) -> Int32
@_silgen_name("umount2") private func unmounted(_ place: UnsafePointer<CChar>, _ flags: Int32) -> Int32
#else
// The administrator's room exists on Linux alone, and nothing below runs without it.
private func mounted(_: String, _: String, _: String?, _: UInt, _: UnsafeRawPointer?) -> Int32 { -1 }
private func unmounted(_: String, _: Int32) -> Int32 { -1 }
#endif

final class OwnedRuntimeInstallAdministratorTests: XCTestCase {
	private typealias Tree = OwnedRuntimeInstallTree
	private typealias Journal = OwnedRuntimeInstallJournal
	private typealias Helper = OwnedRuntimeLifecycleLockAdministratorTests.Helper
	private struct NoTwin: Error {}

	/// The disks of the room: each new one counts its files from one again.
	private final class Volumes {
		private var count = 0
		func new(at place: String) throws {
			try FileManager.default.createDirectory(atPath: place, withIntermediateDirectories: true)
			guard mounted("tmpfs", place, "tmpfs", 0, nil) == 0, chmod(place, 0o755) == 0 else { throw NoTwin() }
		}
		/// A file or folder of another volume with the same number, kind and rights.
		func twin(of path: String) throws -> String {
			var wanted = stat()
			guard lstat(path, &wanted) == 0 else { throw NoTwin() }
			count += 1
			let volume = "/volume-\(count)", folder = wanted.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR)
			try new(at: volume)
			for index in 1...10_000 {
				let twin = volume + "/\(index)"
				let made = folder ? mkdir(twin, 0o755) : Darwin.close(Darwin.open(twin, O_CREAT | O_EXCL | O_RDWR | O_CLOEXEC, 0o600))
				var found = stat()
				guard made == 0, lstat(twin, &found) == 0 else { throw NoTwin() }
				if found.st_ino == wanted.st_ino, found.st_dev != wanted.st_dev, chmod(twin, wanted.st_mode & 0o7777) == 0 { return twin }
				guard (folder ? rmdir(twin) : Darwin.unlink(twin)) == 0 else { throw NoTwin() }
			}
			throw NoTwin()
		}
		/// Runs the body while another file shows under this name.
		func covering<T>(_ path: String, with other: String, _ body: () throws -> T) throws -> T {
			guard mounted(other, path, nil, 0x1000, nil) == 0 else { throw NoTwin() }
			defer { _ = unmounted(path, 2) }
			return try body()
		}
	}
	/// Runs the body while another file is open under this number.
	private func replacing<T>(_ number: Int32, by path: String, _ body: () throws -> T) rethrows -> T {
		let copy = fcntl(number, F_DUPFD_CLOEXEC, 200), other = Darwin.open(path, O_RDONLY | O_CLOEXEC)
		dup2(other, number)
		Darwin.close(other)
		defer { dup2(copy, number); Darwin.close(copy) }
		return try body()
	}

	// =============================
	// ===== 1.1) The trees =====
	// =============================

	func testRootsOwnFoldersAreAProtectedTreeAndNobodyElsesAre() throws {
		try AdministratorRoom.run { room in
			let root = URL(fileURLWithPath: "/Library/Tree")
			try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
			let held = try Tree(root: root, protected: true)
			room.equal(installCause { try held.verify(); try held.verifyAnchor() }, "accepted", "root's own")
			// The room shows the computer's processes, which belong to an account that is not of the room.
			room.equal(installCause { _ = try Tree(root: URL(fileURLWithPath: "/proc"), protected: true, includeChildren: false) },
				"protection-owner-65534", "somebody else's")
			room.equal(installCause { _ = try Tree(root: URL(fileURLWithPath: "/proc"), protected: false, includeChildren: false) }, "accepted", "unprotected")
			try FileManager.default.createDirectory(atPath: "/open/Tree", withIntermediateDirectories: true)
			room.equal(chmod("/open", 0o777), 0, "chmod")
			room.equal(installCause { _ = try Tree(root: URL(fileURLWithPath: "/open/Tree"), protected: true) }, "protection-mode-777", "a folder above")
			room.equal(installCause { _ = try Tree(root: URL(fileURLWithPath: "/open/Tree"), protected: false) }, "accepted", "above an unprotected tree")
		}
	}

	/// The folders above are judged anew at each check of a protected tree, by the rights of what is really held.
	func testBothChecksJudgeTheFoldersAboveAProtectedTree() throws {
		try AdministratorRoom.run { room in
			let root = URL(fileURLWithPath: "/Library/Tree")
			for folder in [root.path, "/open"] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
			room.equal(chmod("/open", 0o777), 0, "chmod")
			for (protected, expected) in [(true, "protection-mode-777"), (false, "accepted")] {
				let held = try Tree(root: root, protected: protected)
				guard let number = heldNumbers("ancestors", of: held).last else { return room.check(false, "a folder is held") }
				replacing(number, by: "/open") {
					room.equal(installCause { try held.verify() }, expected, "the whole check \(protected)")
					room.equal(installCause { try held.verifyAnchor() }, expected, "the short check \(protected)")
				}
				room.equal(installCause { try held.verify(); try held.verifyAnchor() }, "accepted", "afterwards")
			}
		}
	}

	// ==============================
	// ===== 1.2) The ledger =====
	// ==============================

	/// Root's helper, with the product's folder on a disk that counts from one.
	private func helper(_ volumes: Volumes) throws -> Helper {
		try volumes.new(at: "/Library")
		return try Helper()
	}
	private func begin(_ helper: Helper, _ stage: String) throws -> Journal? {
		guard let journal = Journal.create(helper.site) else { return nil }
		let folder = helper.site.support.appendingPathComponent(stage)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
		let held = Darwin.open(folder.path, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(held) }
		try journal.recordRoot(name: stage, descriptor: held)
		return journal
	}
	private let stage = ".runtime-install-" + UUID().uuidString

	func testRootAcknowledgesItsOwnPublication() throws {
		try AdministratorRoom.run { room in
			let helper = try helper(Volumes()), support = helper.site.support.path
			guard let journal = try begin(helper, stage) else { return room.check(false, "root begins a journal in the product's folder") }
			try journal.beginPublication()
			room.equal(Darwin.rename(support + "/" + stage, support + "/Runtime"), 0, "rename")
			room.equal(installCause { try journal.finishPublished() }, "accepted", "acknowledged")
			room.check(Darwin.access(support + "/.runtime-install-journal", F_OK) != 0, "the ledger is gone")
		}
	}

	func testRootTakesOverAndRemovesWhatItsHelperLeft() throws {
		try AdministratorRoom.run { room in
			let helper = try helper(Volumes()), support = helper.site.support.path
			do { room.check(try begin(helper, stage) != nil, "begun") }
			guard let journal = Journal.acquire(helper.site) else { return room.check(false, "taken over") }
			room.equal(installCause { try journal.retireUnpublished() }, "accepted", "removed")
			room.equal(try FileManager.default.contentsOfDirectory(atPath: support).filter { !$0.hasPrefix(".runtime-installer-") }, [], "nothing stays")
		}
	}

	/// A folder of somebody else in the stage's place is neither recorded nor touched.
	func testAFolderThatIsNotRootsOwnStageIsNotRecorded() throws {
		try AdministratorRoom.run { room in
			let volumes = Volumes(), helper = try helper(volumes), path = helper.site.support.path + "/" + stage
			guard let journal = Journal.create(helper.site) else { return room.check(false, "a journal") }
			let ledger = helper.site.support.path + "/.runtime-install-journal", before = try String(contentsOfFile: ledger, encoding: .utf8)
			try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
			let cause = try volumes.covering(path, with: "/proc") { () -> String in
				let foreign = Darwin.open(path, O_RDONLY | O_CLOEXEC)
				defer { Darwin.close(foreign) }
				return installCause { try journal.recordRoot(name: stage, descriptor: foreign) }
			}
			room.equal(cause, "protection", "refused")
			let twin = Darwin.open(try volumes.twin(of: path), O_RDONLY | O_CLOEXEC)
			room.equal(installCause { try journal.recordRoot(name: stage, descriptor: twin) }, "mutated", "another folder with the same number")
			room.equal(try String(contentsOfFile: ledger, encoding: .utf8), before, "the ledger")
		}
	}

	// ==============================================
	// ===== 1.3) The same number elsewhere =====
	// ==============================================

	func testALedgerOfAnotherVolumeWithTheSameNumberIsAnotherLedger() throws {
		try AdministratorRoom.run { room in
			let volumes = Volumes(), helper = try helper(volumes), ledger = helper.site.support.path + "/.runtime-install-journal"
			guard let journal = try begin(helper, stage) else { return room.check(false, "a journal") }
			let before = try String(contentsOfFile: ledger, encoding: .utf8), twin = try volumes.twin(of: ledger)
			let number = heldNumbers("descriptor", of: journal)[0]
			let named = try volumes.covering(ledger, with: twin) { installCause { try journal.beginPublication() } }
			let both = try volumes.covering(ledger, with: twin) { replacing(number, by: twin) { installCause { try journal.beginPublication() } } }
			let held = replacing(number, by: twin) { installCause { try journal.beginPublication() } }
			room.equal([named, both, held], ["mutated", "mutated", "mutated"], "under the name, under both, under the number")
			room.equal(try String(contentsOfFile: ledger, encoding: .utf8), before, "the ledger")
			room.equal(installCause { try journal.beginPublication() }, "accepted", "its own ledger")
		}
	}

	func testAStageOfAnotherVolumeWithTheSameNumberIsNotPublished() throws {
		try AdministratorRoom.run { room in
			let volumes = Volumes()
			try volumes.new(at: "/Library")
			let scratch = try OwnedRuntimeInstallScratch(destination: URL(fileURLWithPath: "/Library/stage"), protected: true)
			let twin = try volumes.twin(of: "/Library/stage"), number = heldNumbers("nodes", of: scratch)[0]
			let named = try volumes.covering("/Library/stage", with: twin) { installCause { try scratch.publishRuntime() } }
			let both = try volumes.covering("/Library/stage", with: twin) { replacing(number, by: twin) { installCause { try scratch.publishRuntime() } } }
			let held = replacing(number, by: twin) { installCause { try scratch.publishRuntime() } }
			room.equal([named, both, held], ["mutated", "mutated", "mutated"], "under the name, under both, under the number")
			room.check(try volumes.covering("/Library/stage", with: twin) { !scratch.retire() }, "nor removed")
			room.equal(installCause { try scratch.publishRuntime() }, "accepted", "its own stage")
			room.equal(Darwin.access("/Library/Runtime", F_OK), 0, "the runtime")
		}
	}
}
#endif
