// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageRemovalTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage Removal Tests
// DESCRIPTION:
// The helper removes files as the administrator, so each one is looked at when its
// turn comes, once it was read again, and at the very last moment. Whatever changed
// at any of these moments, be it for that moment only, stops the removal right there:
// nothing more goes, and nothing that was put in the place of a file goes either.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageRemovalTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	/// The steps of one file's removal: its turn, its reading, the end of its reading, the last moment.
	private enum Turn { static let first = 0, reading = 1, read = 2, last = 3 }

	/// The plain file Info.plist goes right after the folder MacOS.
	private func atInformation(_ bench: Bench, _ steps: [Int: () -> Void]) {
		let last = steps.keys.max() ?? 0
		bench.when({ !bench.exists(bench.file("MacOS")) }, change: steps.keys.min(), (0...last).map { steps[$0] ?? {} })
	}
	/// The removal stops with nothing more gone than when the change was made.
	private func assertStops(_ name: String, line: UInt = #line, _ change: (Bench) throws -> Void) throws {
		try Bench.with { bench in
			let (stage, retirement) = try bench.held()
			try change(bench)
			XCTAssertFalse(stage.retire(after: retirement), name, line: line)
			XCTAssertTrue(bench.done, "\(name): the change took place", line: line)
			XCTAssertFalse(stage.retired(), name, line: line)
			XCTAssertEqual(bench.left(), ["", "Helper.app", "Helper.app/Contents", "Helper.app/Contents/Info.plist"], name, line: line)
		}
	}

	func testAFolderAboveLostForAMomentStopsTheRemoval() throws {
		var undo: () -> Void = {}
		let restore = { undo() }
		for (name, taken) in [("the stage", { $0.stage }), ("the application", { $0.app }), ("the folder itself", { $0.contents })] as [(String, (Bench) -> String)] {
			let lose = { (bench: Bench) in { undo = bench.swap(taken(bench), for: bench.fixture.root.path) } }
			try assertStops(name + ", when its turn comes") { atInformation($0, [Turn.first: lose($0), Turn.reading: restore]) }
			try assertStops(name + ", once it was read") { atInformation($0, [Turn.read: lose($0), Turn.last: restore]) }
			try assertStops(name + ", at the last moment") { atInformation($0, [Turn.last: lose($0)]) }
		}
	}

	func testTheFolderAboveTheStageChangedForAMomentStopsTheRemoval() throws {
		var undo: () -> Void = {}
		let restore = { undo() }
		try assertStops("when its turn comes") { bench in atInformation(bench, [Turn.first: { undo = bench.narrow() }, Turn.reading: restore]) }
		try assertStops("once it was read") { bench in atInformation(bench, [Turn.read: { undo = bench.narrow() }, Turn.last: restore]) }
	}

	func testTheHeldFileLostForAMomentStopsTheRemoval() throws {
		var undo: () -> Void = {}
		let restore = { undo() }
		for turn in [Turn.first, Turn.reading, Turn.read, Turn.last] {
			try assertStops("moment \(turn)") { bench in
				let copy = bench.fixture.root.path + "/copy"
				try bench.fixture.write("words", to: URL(fileURLWithPath: copy))
				let lose = { undo = bench.swap(bench.file("Info.plist"), for: copy) }
				atInformation(bench, turn == Turn.last ? [turn: lose] : [turn: lose, turn + 1: restore])
			}
		}
	}

	/// A number that named something else for a moment is not trusted again, even once all is back in place.
	func testWhatWasOnceLostIsNeverTrustedAgain() throws {
		let root = { (bench: Bench) in bench.fixture.root.path }
		let losses: [(String, [Int], (Bench) throws -> () -> Void)] = [
			("the file", [Turn.first, Turn.read], { bench in
				let copy = root(bench) + "/copy"
				try bench.fixture.write("words", to: URL(fileURLWithPath: copy))
				return bench.swap(bench.file("Info.plist"), for: copy)
			}),
			("the folder above the stage", [Turn.first], { $0.swap($0.support, for: root($0)) }),
			("the application with its name", [Turn.first, Turn.read], { bench in
				let number = bench.swap(bench.app, for: root(bench)), name = bench.replace(bench.app, folder: true)
				return { name(); number() }
			}),
			("the folder, under an application renamed", [Turn.first, Turn.read], { bench in
				let number = bench.swap(bench.contents, for: root(bench)), name = bench.replace(bench.app, folder: true)
				return { name(); number() }
			}),
		]
		for (name, turns, lose) in losses {
			for turn in turns {
				try Bench.with { bench in
					let (stage, retirement) = try bench.held()
					var undo: () -> Void = {}
					atInformation(bench, [turn: { do { undo = try lose(bench) } catch { XCTFail("\(name): \(error)") } }])
					XCTAssertFalse(stage.retire(after: retirement), name)
					XCTAssertTrue(bench.done, name)
					undo()
					XCTAssertFalse(stage.retire(after: retirement), "\(name), given back")
					XCTAssertEqual(bench.left(), ["", "Helper.app", "Helper.app/Contents", "Helper.app/Contents/Info.plist"], "\(name), moment \(turn)")
				}
			}
		}
	}

	/// The names above the file, not only the folders held: a folder moved away takes the helper's files with it.
	func testAFolderMovedAwayAtTheLastMomentKeepsItsFiles() throws {
		for (name, refill) in [("missing", false), ("another", true)] {
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), aside = bench.fixture.root.path + "/aside"
				atInformation(bench, [Turn.last: {
					XCTAssertEqual(Darwin.rename(bench.app, aside), 0)
					if refill { XCTAssertEqual(mkdir(bench.app, 0o755), 0) }
				}])
				XCTAssertFalse(stage.retire(after: retirement), name)
				XCTAssertTrue(bench.done)
				XCTAssertTrue(bench.exists(aside + "/Contents/Info.plist"), name)
				XCTAssertEqual(bench.exists(bench.app), refill, name)
			}
		}
	}

	func testWhatTookTheNameAtTheLastMomentIsNotRemoved() throws {
		try assertStops("a file") { bench in atInformation(bench, [Turn.last: { _ = bench.replace(bench.file("Info.plist"), folder: false) }]) }
	}

	/// A folder is not read, so it is compared at once: the other one was there at that moment.
	func testAFolderReplacedForAMomentStopsTheRemoval() throws {
		var undo: () -> Void = {}
		try Bench.with { bench in
			let (stage, retirement) = try bench.held()
			let folder = bench.file("Resources")
			bench.when({ !bench.exists(folder + "/empty") }, change: 0, [{ undo = bench.replace(folder, folder: true) }, { undo() }])
			XCTAssertFalse(stage.retire(after: retirement))
			XCTAssertTrue(bench.done)
			XCTAssertTrue(bench.exists(folder))
			XCTAssertTrue(bench.exists(bench.fixture.program.path))
		}
	}

	// ===================
	// ===== Its text =====
	// ===================

	/// A program that has the file in its memory changes it without a new date: only its text tells.
	func testATextChangedInMemoryStopsTheRemoval() throws {
		let size = 70_000
		for place in [0, 1, 65_535, 65_536, size - 1] {
			try Bench.with { bench in
				let path = bench.file("Info.plist")
				try bench.fixture.write(String(repeating: "x", count: size), to: URL(fileURLWithPath: path))
				let opened = Darwin.open(path, O_RDWR | O_CLOEXEC)
				let memory = try XCTUnwrap(mmap(nil, size, PROT_READ | PROT_WRITE, MAP_SHARED, opened, 0))
				Darwin.close(opened)
				defer { munmap(memory, size) }
				// The first change of a page dates the file; the next ones do not.
				for each in stride(from: 0, to: size, by: 4096) { memory.storeBytes(of: 0x78, toByteOffset: each, as: UInt8.self) }
				memory.storeBytes(of: 0x78, toByteOffset: size - 1, as: UInt8.self)
				let (stage, retirement) = try bench.held()
				atInformation(bench, [Turn.first: { memory.storeBytes(of: 0x79, toByteOffset: place, as: UInt8.self) }])
				XCTAssertFalse(stage.retire(after: retirement), "byte \(place)")
				XCTAssertTrue(bench.done)
				XCTAssertTrue(bench.exists(path), "byte \(place)")
			}
		}
	}

	private func dates(_ path: String, _ modified: timespec) {
		XCTAssertEqual(utimensat(AT_FDCWD, path, [timespec(tv_sec: modified.tv_sec, tv_nsec: 0), modified], 0), 0)
	}
	/// Each date counts, to the nanosecond, even when all the rest is as it was.
	func testAFileWithAnotherDateStopsTheRemoval() throws {
		let cases: [(String, (timespec) -> timespec)] = [
			("another second", { timespec(tv_sec: $0.tv_sec - 5, tv_nsec: $0.tv_nsec) }),
			("another part of the second", { timespec(tv_sec: $0.tv_sec, tv_nsec: ($0.tv_nsec + 1000) % 1_000_000_000) }),
			("the same date, given again", { $0 }),
		]
		for (name, change) in cases {
			try assertStops(name) { bench in
				let path = bench.file("Info.plist"), first = Bench.state(path).st_mtimespec
				atInformation(bench, [Turn.first: { self.dates(path, change(first)) }])
			}
		}
	}

	/// The file is made and touched within one second: only the last digits of its change date differ.
	func testAFileTouchedWithinTheSameSecondStopsTheRemoval() throws {
		var close = false
		for _ in 0..<5 where !close {
			try assertStops("touched") { bench in
				let path = bench.file("Info.plist")
				atInformation(bench, [Turn.first: {
					let first = Bench.state(path)
					// The best moment is early in a second; a slow computer is given other chances.
					self.dates(path, first.st_mtimespec)
					close = Bench.state(path).st_ctimespec.tv_sec == first.st_ctimespec.tv_sec
				}])
			}
		}
	}

	// ==========================
	// ===== First and last =====
	// ==========================

	/// Security cannot read a program whose files are gone: its image, still held, answers for it.
	func testTheRemovalDoesNotAskForASignatureItIsRemoving() throws {
		try Bench.with { bench in
			let (stage, retirement) = try bench.held()
			bench.when({ !bench.exists(bench.file("Resources/empty")) }, [{ bench.fixture.signer = Data("nobody".utf8) }])
			XCTAssertTrue(stage.retire(after: retirement))
			XCTAssertTrue(bench.done)
			XCTAssertEqual(bench.left(), [])
		}
	}

	func testARemovalRefusedBeforeItStartsLetsNothingGo() throws {
		try Bench.with { bench in
			let (stage, retirement) = try bench.held(), files = openDescriptors()
			bench.fixture.users = (501, 501)
			XCTAssertFalse(stage.retire(after: retirement))
			XCTAssertFalse(stage.captured())
			XCTAssertEqual(openDescriptors(), files, "all is still held")
			bench.fixture.users = (0, 0)
			XCTAssertTrue(stage.captured())
			bench.fixture.signer = Data("another".utf8)
			XCTAssertFalse(stage.captured())
			bench.fixture.signer = Data("one signer".utf8)
			XCTAssertTrue(stage.retire(after: retirement))
			XCTAssertFalse(stage.captured())
		}
	}

	/// Each hold on the folder above the stage is looked at before the publisher is let go.
	func testEachHoldOnTheFolderAboveIsLookedAtFirst() throws {
		var index = 0, count = 0
		repeat {
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), files = openDescriptors(), whole = bench.left()
				let own = bench.holders(bench.support).filter { !bench.publisherFiles.contains($0) }
				count = own.count
				let undo = Bench.lose(own[index])
				var back = false
				bench.publisherMoment = { if !back { back = true; undo() } }
				XCTAssertFalse(stage.retire(after: retirement), "\(index) of \(count)")
				if !back { undo() }
				XCTAssertEqual(openDescriptors(), files, "\(index) of \(count)")
				XCTAssertEqual(bench.left(), whole, "\(index) of \(count)")
			}
			index += 1
		} while index < count
		XCTAssertGreaterThanOrEqual(count, 3)
	}

	/// The publisher is looked at for itself, then once more for the image it runs: the second look counts too.
	func testAPublisherLostBetweenItsTwoLooksStopsTheRemoval() throws {
		for lost in 1...2 {
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), whole = bench.left()
				var looks = 0
				bench.publisherMoment = { looks += 1; bench.fixture.publisherUsers = looks == lost ? (502, 502) : (501, 501) }
				XCTAssertFalse(stage.retire(after: retirement), "look \(lost)")
				XCTAssertEqual(bench.left(), whole, "look \(lost)")
				bench.publisherMoment = nil
				bench.fixture.publisherUsers = (501, 501)
				XCTAssertTrue(stage.retire(after: retirement), "nothing was let go meanwhile")
			}
		}
	}

	func testARightLostOnceAllIsGoneLeavesTheEndForLater() throws {
		try Bench.with { bench in
			let (stage, retirement) = try bench.held()
			bench.when({ !bench.exists(bench.stage) }, [{ bench.fixture.users = (501, 501) }])
			XCTAssertFalse(stage.retire(after: retirement))
			XCTAssertTrue(bench.done)
			XCTAssertFalse(stage.retired())
			bench.fixture.users = (0, 0)
			XCTAssertTrue(stage.retire(after: retirement))
			XCTAssertTrue(stage.retired())
		}
	}

	/// The folder above is written to the disk through its own number, or nothing is let go.
	func testTheFolderAboveLostOnceAllIsGoneKeepsTheRest() throws {
		try Bench.with { bench in
			let (stage, retirement) = try bench.held()
			var files: Set<Int32> = [], undo: () -> Void = {}
			bench.when({ !bench.exists(bench.stage) }, [{ files = openDescriptors(); undo = bench.swap(bench.support, for: bench.fixture.root.path) }])
			XCTAssertFalse(stage.retire(after: retirement))
			XCTAssertTrue(bench.done)
			undo()
			XCTAssertEqual(openDescriptors(), files)
			XCTAssertFalse(stage.retired())
		}
	}

	func testAFileThatCannotBeClosedAtTheEndKeepsTheStageOwed() throws {
		try Bench.with { bench in
			var number: ino_t = 0
			number = Bench.state(bench.file("Info.plist")).st_ino
			let (stage, retirement) = try bench.held()
			bench.when({ !bench.exists(bench.stage) }, [{
				let left = openDescriptors().filter { var value = stat(); return fstat($0, &value) == 0 && value.st_ino == number }
				XCTAssertEqual(left.count, 1, "the first look at the whole stage still holds it")
				left.forEach { _ = Darwin.close($0) }
			}])
			XCTAssertFalse(stage.retire(after: retirement))
			XCTAssertTrue(bench.done)
			XCTAssertFalse(stage.retired())
			XCTAssertFalse(stage.captured())
			XCTAssertFalse(stage.retire(after: retirement), "and it does not become closed later")
		}
	}

	/// The folder above changed just before the stage itself went: the end is not claimed on that look.
	func testTheFolderAboveIsLookedAtAgainAfterTheLastRemoval() throws {
		try Bench.with { bench in
			let (stage, retirement) = try bench.held()
			var undo: () -> Void = {}
			bench.when({ !bench.exists(bench.app) }, [{}, { undo = bench.narrow() }])
			XCTAssertFalse(stage.retire(after: retirement))
			XCTAssertTrue(bench.done)
			XCTAssertFalse(bench.exists(bench.stage))
			XCTAssertFalse(stage.retired())
			undo()
			XCTAssertTrue(stage.retire(after: retirement))
		}
	}
}
#endif
