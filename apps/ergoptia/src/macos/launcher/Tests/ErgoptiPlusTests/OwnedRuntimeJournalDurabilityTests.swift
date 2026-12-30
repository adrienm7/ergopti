// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeJournalDurabilityTests.swift

// ==============================================================================
// MODULE: Owned Runtime Journal Durability Tests
// DESCRIPTION:
// What the journal of an install puts on the disk itself, and when: after a power
// cut the ledger and the folders tell the same story, and nothing is removed or
// published before the line that announces it is safe.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeJournalDurabilityTests: XCTestCase {
	private typealias Journal = OwnedRuntimeInstallJournal
	private typealias Scene = OwnedRuntimeInstallSystemScene

	/// What a step puts on the disk, in order: the ledger, a folder, and between them each name it removes.
	private func order(_ scene: Scene, _ room: AdministratorRoom, _ step: () throws -> Void) -> [String] {
		var order: [String] = []
		let end = scene.run([.fsync, .unlinkat], step, turn: { call, arguments in
			if call == .unlinkat { order.append("removes " + Scene.name(arguments)); return .usual }
			var held = stat()
			guard fstat(Int32(arguments[0]), &held) == 0 else { return .fails(errno) }
			order.append(held.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) ? "folder" : "ledger")
			return .usual
		})
		room.equal(end.cause, "accepted", "the step")
		return order
	}

	func testEachLineIsSafeBeforeTheNextStep() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), files = try OwnedRuntimeJournalFixture(), line = ["ledger", "folder"]
			var made: Journal?
			room.equal(order(scene, room) { made = try Journal.fixtureCreate(parent: files.parent) }, line, "a new ledger")
			guard let journal = made else { return room.check(false, "a journal") }
			try files.makeFolder()
			room.equal(order(scene, room) { try files.recordRoot(in: journal) }, ["folder"] + line, "the stage")
			try files.makeFile("main")
			room.equal(order(scene, room) { try files.record("main", in: journal) }, ["folder"] + line, "a file")
			room.equal(order(scene, room) { try journal.beginPublication() }, line, "the announcement")
			room.equal(Darwin.rename(files.stageURL.path, files.parent.path + "/Runtime"), 0, "published")
			let last = ["folder", "removes .runtime-install-journal", "folder"]
			room.equal(order(scene, room) { try journal.fixtureFinishPublished() }, last, "the acknowledgment")
		}
	}

	func testEachRemovalIsSafeBeforeTheNextOne() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), files = try OwnedRuntimeJournalFixture(), journal = try files.begin(), line = ["ledger", "folder"]
			let names = ["receipt", "main", "App", files.stage]
			let expected = names.flatMap { line + ["removes " + $0, "folder"] + line } + ["removes .runtime-install-journal", "folder"]
			room.equal(order(scene, room) { try journal.retireUnpublished() }, expected, "the rollback")
		}
	}

	/// The folder that is about to go is opened as a folder: a file that took its place is not even opened.
	func testAFileInTheRemovedFoldersPlaceIsNotOpened() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let files = try OwnedRuntimeJournalFixture(), journal = try files.begin()
			let foreign = files.parent.path + "-file"
			try Data("user".utf8).write(to: URL(fileURLWithPath: foreign))
			defer { Darwin.unlink(foreign) }
			var swapped = false
			let end = Scene(room).run([.openat], { try journal.retireUnpublished() }, turn: { _, arguments in
				// Only the opening before a removal does not wait: the ones on the way to a file open folders alone.
				guard Scene.name(arguments) == "App", Int32(truncatingIfNeeded: arguments[2]) & O_NONBLOCK != 0 else { return .usual }
				let folder = Int32(arguments[0])
				room.equal([Darwin.renameat(folder, "App", folder, "former"), linkat(AT_FDCWD, foreign, folder, "App", 0)], [0, 0], "in its place")
				swapped = true
				return .usual
			})
			room.check(swapped, "the folder's turn came")
			room.equal(end.cause, "cleanupPending", "refused at the opening")
		}
	}

	/// A mark that joins the slash before it makes another name of the whole: such a file is not one of the stage.
	func testANameThatJoinsTheSlashBeforeItIsNotRecorded() throws {
		let files = try OwnedRuntimeJournalFixture(), journal = try Journal.fixtureCreate(parent: files.parent), name = "\u{301}main"
		try files.makeFolder()
		try files.recordRoot(in: journal)
		try files.makeFile(name)
		let before = try files.lines(), path = files.stage + "/" + name
		XCTAssertEqual(installCause { try files.record(name, in: journal) }, "source-journal-relative-\(path.utf8.count)-\(name)")
		XCTAssertEqual(try files.lines(), before)
	}

	/// Root takes over the ledger of root alone: whoever owns the file could have written what is to be removed.
	func testRootTakesNoLedgerOfSomebodyElseOver() throws {
		try AdministratorRoom.run { room in
			let helper = try OwnedRuntimeLifecycleLockAdministratorTests.Helper()
			do { room.check(Journal.create(helper.site) != nil, "root's own ledger") }
			var ledger = stat()
			room.equal(lstat(helper.site.support.path + "/.runtime-install-journal", &ledger), 0, "the ledger")
			let scene = Scene(room)
			for (owner, expected) in [(uid_t(0), true), (501, false)] {
				var taken: Bool?
				_ = scene.run([.fstat, .stat], { taken = Journal.acquire(helper.site) != nil }, turn: { call, arguments in
					Scene.looking(call, arguments) { if $0.pointee.st_ino == ledger.st_ino, $0.pointee.st_dev == ledger.st_dev { $0.pointee.st_uid = owner } }
				})
				room.equal(taken, expected, "a ledger of user \(owner)")
			}
		}
	}
}
#endif
