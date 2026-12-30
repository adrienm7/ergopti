// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageSystemTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage System Tests
// DESCRIPTION:
// The helper's stage when the system answers otherwise for one moment: another file
// under a number, a list of rights that cannot be read, a disk that did not keep a
// removal. What is not certain is not held, and what is not certain is not removed.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageSystemTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	private typealias System = VHIDReportStageSystem

	// =======================
	// ===== To hold it =====
	// =======================

	func testAFolderIsOpenedAsAFolderOnly() throws {
		try System.run { room, system in
			try Bench.with { bench in
				var opened: [String: Int] = [:]
				system.open = { name, flags in
					if ["Contents", "MacOS", "Resources"].contains(name) {
						opened[name, default: 0] += 1
						room.check(flags & O_DIRECTORY != 0, "\(name) is opened as a folder")
						room.check(flags & O_NOFOLLOW != 0, "\(name) is no link")
					}
					return .usual
				}
				room.check(try bench.captures {}, "held")
				room.equal(opened, ["Contents": 2, "MacOS": 2, "Resources": 2], "once for the first look, once to hold it")
			}
		}
	}

	/// The first look opens the file, then the helper opens it for itself and is given another file with the same text.
	func testAnotherFileUnderTheNumberIsNotHeld() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let copy = bench.fixture.root.path + "/copy"
				try bench.fixture.write("words", to: URL(fileURLWithPath: copy))
				var opened = 0
				system.open = { name, flags in
					if name != "Info.plist" { return .usual }
					opened += 1
					return opened == 2 ? .gives(Int(Darwin.open(copy, flags))) : .usual
				}
				room.check(!(try bench.captures {}), "another file")
				room.equal(opened, 2, "opened")
				room.equal(bench.refusal, "mutated", "why")
			}
			system.usual()
			try Bench.with { bench in
				var given = 0
				system.control = { number, command, least in
					guard command == F_DUPFD_CLOEXEC, least == 0, System.inode(number) == Bench.state(bench.fixture.program.path).st_ino else { return .usual }
					given += 1
					return .gives(Int(Darwin.open(bench.file("Info.plist"), O_RDONLY | O_CLOEXEC)))
				}
				room.check(!(try bench.captures {}), "another file as the program")
				room.equal(given, 1, "given")
			}
		}
	}

	/// The first number of all is given back just before the program is held a second time.
	func testAProgramNumberedZeroIsHeldAsAnyOther() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let program = Bench.state(bench.fixture.program.path).st_ino
				system.control = { number, command, least in
					if command == F_DUPFD_CLOEXEC && least == 0 && System.inode(number) == program { Darwin.close(STDIN_FILENO) }
					return .usual
				}
				let (stage, retirement) = try bench.held()
				room.check(stage.captured(), "held")
				room.equal(System.inode(STDIN_FILENO), program, "the first number is the program's")
				room.check(stage.retire(after: retirement), "removed")
				room.equal(System.inode(STDIN_FILENO), 0, "given back")
			}
		}
	}

	/// Unknown rights are not good rights, whenever they are asked for.
	func testAFileWhoseListOfRightsCannotBeReadIsNeitherHeldNorRemoved() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let file = Bench.state(bench.file("Info.plist")).st_ino
				var first: Int32?, refused = 0
				system.control = { number, command, _ in
					guard command == F_GETFD, System.inode(number) == file else { return .usual }
					first = first ?? number
					if number == first { return .usual }
					refused += 1
					return .fails(EIO)
				}
				room.check(!(try bench.captures {}), "not held")
				room.equal(refused, 1, "asked by the helper itself")
				room.equal(bench.refusal, "mutated", "why")
			}
			system.usual()
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), file = Bench.state(bench.file("Info.plist")).st_ino
				bench.when({ !bench.exists(bench.file("MacOS")) }, [{
					system.control = { number, command, _ in command == F_GETFD && System.inode(number) == file ? .fails(EIO) : .usual }
				}])
				room.check(!stage.retire(after: retirement), "not removed")
				system.usual()
				room.check(bench.exists(bench.file("Info.plist")), "still there")
				room.check(stage.retire(after: retirement), "then removed")
			}
		}
	}

	/// Each weighs on the disk what it may at most; the disk answers at once instead of reading five hundred megabytes.
	func testAStageOfTheLargestSizeIsHeldAndNotOneByteMore() throws {
		let limit: off_t = 536_870_912, largest = limit / 2
		for more: off_t in [0, 1] {
			try System.run { room, system in
				try Bench.with { bench in
					let names = [bench.file("Resources/a"), bench.file("Resources/b")]
					let others = Bench.state(bench.file("Info.plist")).st_size + Bench.state(bench.fixture.program.path).st_size
					for path in names { try bench.fixture.write("", to: URL(fileURLWithPath: path)) }
					room.equal(truncate(names[0], largest), 0, "the first")
					room.equal(truncate(names[1], largest - others + more), 0, "the second")
					system.read = { number, _, offset in
						var file = stat()
						guard fstat(number, &file) == 0, file.st_size > 1_000_000 else { return .usual }
						return .gives(Int(file.st_size - offset))
					}
					room.equal(try bench.captures {}, more == 0, "\(more) more")
					room.equal(bench.refusal, more == 0 ? "untraced-cleanupPending" : "source", "why")
				}
			}
		}
	}

	/// A size that is none is refused, not taken for an empty file.
	func testAFileWithoutASizeIsNotHeld() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let file = Bench.state(bench.file("Info.plist")).st_ino
				var wrong = false
				system.look = { _, value in if wrong && value.st_ino == file { value.st_size = -1 } }
				let held = try bench.captures {
					// From the question before this file, the first of its folder, to the next one.
					bench.when({ bench.isHeld(bench.contents) }, change: 0, [{ wrong = true }, { wrong = false }])
				}
				room.check(!held && bench.done, "not held")
				system.usual()
				room.equal(bench.refusal, "source", "why")
			}
		}
	}

	// ====================
	// ===== To read =====
	// ====================

	func testAReadThatWasInterruptedIsDoneAgain() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let file = Bench.state(bench.file("Info.plist"))
				var first: Int32?, asked: [Int] = []
				system.read = { number, count, _ in
					guard System.inode(number) == file.st_ino else { return .usual }
					first = first ?? number
					if number == first { return .usual }
					asked.append(count)
					return asked.count == 1 ? .fails(EINTR) : .usual
				}
				room.check(try bench.captures {}, "held")
				room.equal(asked, [5, 5], "twice, and no more than it has")
			}
		}
	}

	func testTheRestOfAFileIsAllThatIsAskedFor() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let file = Bench.state(bench.file("Info.plist")).st_ino
				var first: Int32?, asked: [Int] = []
				system.read = { number, count, _ in
					guard System.inode(number) == file else { return .usual }
					first = first ?? number
					if number == first { return .usual }
					asked.append(count)
					return asked.count == 1 ? .gives(2) : .usual
				}
				_ = try bench.captures {}
				room.equal(asked, [5, 3], "what is left")
			}
		}
	}

	/// The disk tells names that no folder can hold, or the program twice, once the stage was found whole.
	func testAFolderThatTellsStrangeNamesIsRefused() throws {
		let program = VHIDReportFixture.programName
		try System.run { room, system in
			func refusal(_ folder: String, _ names: [String]) throws -> String? {
				try Bench.with { bench in
					let own = Bench.state(bench.file(folder)).st_ino, name = folder.isEmpty ? "Contents" : folder
					var opened = 0, told = 0
					system.open = { path, flags in
						if path == name && flags & O_NONBLOCK != 0 { opened += 1 }
						return .usual
					}
					system.list = { number in
						guard opened == 2, told == 0, System.inode(number) == own else { return nil }
						told += 1
						return names
					}
					let held = try bench.captures {}
					system.usual()
					room.equal(told, 1, "\(names) told")
					return held ? nil : bench.refusal
				}
			}
			room.check(try refusal("MacOS", [program]) == nil, "the program alone")
			room.check(try refusal("MacOS", [program, program]) != nil, "the program twice")
			room.check(try refusal("", ["Info.plist", "MacOS/" + program]) != nil, "a path")
			let before = system.nameless
			room.check(try refusal("", ["", "Info.plist", "MacOS"]) != nil, "no name at all")
			room.equal(system.nameless, before, "the disk is not asked for it")
		}
	}

	/// The system was interrupted while it told who the helper is, not while it read the file.
	func testAnInterruptionElsewhereIsNotOneOfTheReading() throws {
		for ends in [false, true] {
			try System.run { room, system in
				try Bench.with { bench in
					let file = Bench.state(bench.file("Info.plist")).st_ino
					var first: Int32?, failed = false, read = 0
					system.read = { number, _, _ in
						guard System.inode(number) == file else { return .usual }
						first = first ?? number
						if number == first { return .usual }
						read += 1
						if read == 50 { bench.fixture.users = (501, 501) }
						return ends ? .gives(0) : .usual
					}
					let held = try bench.captures { system.hear = { _, _, _ in failed.toggle(); return failed ? .fails(EINTR) : .usual } }
					system.usual()
					room.equal(held, !ends, "ends: \(ends)")
					room.equal(read, 1, "read once")
					if ends { room.equal(bench.refusal, "source", "why") }
				}
			}
		}
	}
}
#endif
