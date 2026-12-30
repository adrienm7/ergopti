// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallJournalSystemTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Journal System Tests
// DESCRIPTION:
// The journal of an install when the system answers otherwise, one call at a time:
// every failure stops the step, each look at a file is as strict as its place asks,
// and a line is written whole or refused.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallJournalSystemTests: XCTestCase {
	private typealias Journal = OwnedRuntimeInstallJournal
	private typealias Scene = OwnedRuntimeInstallSystemScene
	private typealias Change = OwnedRuntimeLookChange

	/// A stage with one folder and one file in it, recorded.
	private func begun() throws -> (OwnedRuntimeJournalFixture, Journal) {
		let files = try OwnedRuntimeJournalFixture(), journal = try Journal.fixtureCreate(parent: files.parent)
		try files.makeFolder()
		try files.recordRoot(in: journal)
		try files.makeFolder("App")
		try files.record("App", in: journal)
		try files.makeFile("App/main")
		try files.record("App/main", in: journal)
		return (files, journal)
	}
	private func create() throws -> Scene.Step {
		let files = try OwnedRuntimeJournalFixture()
		return { _ = try Journal.fixtureCreate(parent: files.parent) }
	}
	private func recover() throws -> Scene.Step {
		let files = try OwnedRuntimeJournalFixture()
		do { _ = try Journal.fixtureCreate(parent: files.parent) }
		return { _ = try files.recover() }
	}
	private func recordRoot() throws -> Scene.Step {
		let files = try OwnedRuntimeJournalFixture(), journal = try Journal.fixtureCreate(parent: files.parent)
		try files.makeFolder()
		return { try files.recordRoot(in: journal) }
	}
	private func recordFile() throws -> Scene.Step {
		let (files, journal) = try begun()
		try files.makeFile("App/late")
		return { try files.record("App/late", in: journal) }
	}
	private func announce() throws -> Scene.Step {
		let (files, journal) = try begun()
		return { [files] in _ = files; try journal.beginPublication() }
	}
	private func finish() throws -> Scene.Step {
		let (files, journal) = try begun()
		try journal.beginPublication()
		XCTAssertEqual(Darwin.rename(files.stageURL.path, files.parent.path + "/Runtime"), 0)
		return { [files] in _ = files; try journal.fixtureFinishPublished() }
	}
	private func rollBack() throws -> Scene.Step {
		let (files, journal) = try begun()
		return { [files] in _ = files; try journal.retireUnpublished() }
	}
	private var steps: [(String, () throws -> Scene.Step)] {
		let first: [(String, () throws -> Scene.Step)] = [("create", create), ("recover", recover), ("root", recordRoot), ("file", recordFile)]
		let then: [(String, () throws -> Scene.Step)] = [("announce", announce), ("finish", finish), ("roll back", rollBack)]
		return first + then
	}

	func testEveryFailureOfTheSystemStopsTheStep() throws {
		for (name, prepare) in steps {
			try AdministratorRoom.run(as: .sameUser) { room in try Scene(room).refusesEveryFailure(name, prepare) }
		}
	}

	func testNumberZeroIsANumberForEveryStep() throws {
		for (name, prepare) in steps where name != "announce" {
			try AdministratorRoom.run(as: .sameUser) { room in try Scene(room).takesNumberZero(name, prepare) }
		}
	}

	// ====================================
	// ===== 1.1) What a look asks =====
	// ====================================

	/// Which looks of a whole check refuse a change: at the folder of the install, at those above it, at the ledger.
	private func check(_ change: Change, _ above: Int) -> [Bool] {
		let place = [.volume, .number, .kind, .rights, .account, .group].contains(change)
		let ledger = [.volume, .number, .kind, .rights, .account, .links].contains(change)
		return anchor(place, above) + [ledger, [.volume, .number].contains(change)]
	}
	private func anchor(_ refuses: Bool, _ above: Int) -> [Bool] {
		[refuses, refuses] + [Bool](repeating: false, count: above) + [Bool](repeating: refuses, count: above - 1)
	}
	/// A line is added after a whole check and a look at the ledger's size alone.
	private func line(_ change: Change, _ above: Int) -> [Bool] { check(change, above) + [false] }
	private func node(_ change: Change, folder: Bool) -> Bool {
		[.volume, .number, .kind, .rights, .account].contains(change) || change == .links && !folder
	}
	private func assertLooks(_ name: String, at changes: [Change] = Change.allCases, _ prepare: @escaping () throws -> Scene.Step,
		upTo last: ((Int) -> Int)? = nil, _ refusing: @escaping (Change, Int) -> [Bool]) throws {
		for change in changes {
			try AdministratorRoom.run(as: .sameUser) { room in
				let above = try OwnedRuntimeJournalFixture().parent.pathComponents.count
				let expected = refusing(change, above).enumerated().filter { !$0.element }.map(\.offset)
				room.equal(try Scene(room).overlooked(change, name, upTo: last?(above), prepare), expected, "\(name) \(change)")
			}
		}
	}

	/// The ledger is the very file that was opened, a file of one name that its owner alone may use.
	func testALedgerIsTakenAsItIsNamed() throws {
		let opening = { [self] (change: Change, above: Int) -> [Bool] in
			let place = [.volume, .number, .kind, .rights, .account, .group].contains(change)
			let named = [Bool](repeating: place, count: 2 * (above - 1))
			let taken = [true] + [Bool](repeating: place, count: above - 1) + [Bool](repeating: false, count: above) + [true, true]
			return named + taken + check(change, above)
		}
		try assertLooks("create", create) { opening($0, $1) + self.line($0, $1) }
		// A ledger that is read has the size it says.
		try assertLooks("recover", recover) { opening($0, $1) + self.check($0, $1) + [$0 == .size] + self.check($0, $1) }
	}

	func testWhatIsRecordedIsWhatTheNameShows() throws {
		try assertLooks("root", recordRoot) { change, above in
			self.check(change, above) + [self.node(change, folder: true), self.node(change, folder: true)] + self.line(change, above)
		}
		try assertLooks("file", recordFile) { change, above in
			let folders = [Bool](repeating: self.node(change, folder: true), count: 4)
			return self.check(change, above) + folders + [self.node(change, folder: false), self.node(change, folder: false)] + self.line(change, above)
		}
	}

	func testAnAnnouncementLooksAtTheLedger() throws {
		try assertLooks("announce", announce) { self.line($0, $1) }
	}

	/// Every published file is the one that was recorded, on the whole way to it, and the runtime still is at the end.
	func testAPublicationIsWhatWasRecorded() throws {
		try assertLooks("finish", finish) { change, above in
			let folder = self.node(change, folder: true), file = self.node(change, folder: false)
			// The former name answers that nothing is there: no change shows in it.
			let runtime = [false, folder, folder], app = [folder, folder], main = [folder, folder, file, file]
			return self.check(change, above) + runtime + app + main + self.check(change, above) + [folder]
		}
	}

	/// A file is looked at by its name, by its number, and by its name again just before it goes. The file is followed,
	/// which goes first; its folder and the stage go the same way.
	func testARollbackRemovesWhatWasRecorded() throws {
		func looks(_ change: Change, _ above: Int) -> [Bool] {
			let file = self.node(change, folder: false), check = self.check(change, above), line = self.line(change, above)
			let folders = [Bool](repeating: self.node(change, folder: true), count: 4)
			return check + folders + line + check + [file, file] + check + [file] + line
		}
		for change in [Change.number, .links] {
			try assertLooks("roll back", at: [change], rollBack, upTo: { looks(change, $0).count }, looks)
		}
	}

	/// The access list is asked of every file that is held: one that cannot be read stops the step.
	func testAnAccessListThatCannotBeReadIsARefusal() throws {
		let unreadable = "protection-acl-read-errno-\(EBADF)"
		func files(_ count: Int) -> [String] { [String](repeating: "protection", count: count) }
		let removals = { (check: [String], line: [String]) -> [String] in
			var all = check
			for depth in [2, 1, 0] { all += files(depth); all += line; all += check; all += files(1); all += check; all += line }
			return all + check
		}
		typealias Expected = ([String], [String]) -> [String]
		let expectations: [Expected] = [{ $0 + files(1) + $1 }, { $0 + files(3) + $1 }, { $1 }, { check, _ in check + files(4) + check }, removals]
		let names = ["root", "file", "announce", "finish", "roll back"]
		for (name, expected) in zip(names, expectations) {
			guard let prepare = steps.first(where: { $0.0 == name })?.1 else { return XCTFail(name) }
			try AdministratorRoom.run(as: .sameUser) { room in
				let above = try OwnedRuntimeJournalFixture().parent.pathComponents.count
				let check = [String](repeating: unreadable, count: 1 + above) + ["protection"]
				// A ledger that is closed when the line is to be added has no end to go to.
				room.equal(try Scene(room).closingAfterEachLook(name, prepare), expected(check, check + ["cleanupPending"]), name)
			}
		}
	}

	/// A folder is opened as a folder: what took its place in between is not even looked at.
	func testAFileInAFoldersPlaceIsNotOpened() throws {
		for (name, prepare) in [("finish", finish), ("roll back", rollBack)] as [(String, () throws -> Scene.Step)] {
			try AdministratorRoom.run(as: .sameUser) { room in
				let step = try prepare(), foreign = try OwnedRuntimeJournalFixture().parent.path + "-file"
				try Data("user".utf8).write(to: URL(fileURLWithPath: foreign))
				defer { Darwin.unlink(foreign) }
				let end = Scene(room).run([.openat], step, turn: { _, arguments in
					let wanted = Scene.name(arguments), folder = Int32(arguments[0])
					guard wanted == "App" else { return .usual }
					room.equal([Darwin.renameat(folder, "App", folder, "former"), linkat(AT_FDCWD, foreign, folder, "App", 0)], [0, 0], "in its place")
					return .usual
				})
				room.equal(end.cause, "cleanupPending", name)
			}
		}
	}

	// ==========================
	// ===== 1.2) A line =====
	// ==========================

	func testALineIsWrittenWholeOrRefused() throws {
		let line = #"{"kind":"publication-intent"}"# + "\n"
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			for part in [5, 1, line.utf8.count - 1, 0] {
				let (files, journal) = try self.begun(), before = try String(contentsOf: files.ledger, encoding: .utf8)
				let end = scene.run([.write], at: 0, { try journal.beginPublication() }, turn: { _, arguments in
					guard part > 0, let bytes = UnsafeRawPointer(bitPattern: arguments[1]) else { return .gives(0) }
					return .gives(Darwin.write(Int32(arguments[0]), bytes, part))
				})
				room.equal(end.cause, part > 0 ? "accepted" : "cleanupPending", "\(part) bytes at first")
				room.equal(try String(contentsOf: files.ledger, encoding: .utf8), part > 0 ? before + line : before, "\(part): the ledger")
			}
		}
	}

	/// A ledger whose size is below nothing is not one more line's place.
	func testALedgerOfNoSizeIsRefused() throws {
		for (name, prepare) in [("announce", announce), ("recover", recover)] as [(String, () throws -> Scene.Step)] {
			try AdministratorRoom.run(as: .sameUser) { room in
				let end = Scene(room).run([.fstat], try prepare(), turn: { _, arguments in
					guard let look = UnsafeMutablePointer<stat>(bitPattern: arguments[1]), fstat(Int32(arguments[0]), look) == 0 else { return .fails(errno) }
					if look.pointee.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) { look.pointee.st_size = -1 }
					return .gives(0)
				})
				room.equal(end.cause, "cleanupPending", name)
			}
		}
	}

	/// What never opened is not closed: another thread may own what a wrong number leads to.
	func testALedgerThatDidNotOpenIsNotClosed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), files = try OwnedRuntimeJournalFixture()
			var wrong = 0
			let end = scene.run([.close], { _ = try files.recover() }, turn: { _, arguments in
				if Int32(truncatingIfNeeded: arguments[0]) < 0 { wrong += 1 }
				return .usual
			})
			room.equal(end.cause, "cleanupPending", "there is no ledger")
			room.equal(wrong, 0, "numbers that are none")
		}
	}

	/// What the disk does not vouch for whole is not read.
	func testALedgerReadInPartIsRefused() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let end = Scene(room).run([.pread], at: 0, try self.recover(), turn: { _, arguments in
				let read = pread(Int32(arguments[0]), UnsafeMutableRawPointer(bitPattern: arguments[1]), arguments[2], off_t(arguments[3]))
				return .gives(read - 1)
			})
			room.check(end.met, "read")
			room.equal(end.cause, "cleanupPending", "refused")
		}
	}
}
#endif
