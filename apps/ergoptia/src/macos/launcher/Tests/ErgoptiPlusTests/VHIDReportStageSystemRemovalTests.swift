// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportStageSystemRemovalTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Stage System Removal Tests
// DESCRIPTION:
// What the helper removes when the system answers otherwise for one moment, and the
// last looks at a stage before it is held: each mark of a file counts by itself, a
// folder that moved at the removal stops the rest for good.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class VHIDReportStageSystemRemovalTests: XCTestCase {
	private typealias Bench = VHIDReportStageBench
	private typealias System = VHIDReportStageSystem

	// =========================
	// ===== To remove it =====
	// =========================

	func testEachMarkOfAFileCountsByItself() throws {
		try assertMarks([
			("another name of the file", { $0.st_nlink += 1 }), ("its size", { $0.st_size += 1 }), ("its owner", { $0.st_uid += 1 }), ("its rights", { $0.st_mode |= 1 }),
		])
	}
	func testEachDateOfAFileCountsByItself() throws {
		try assertMarks([
			("the second of its date", { $0.st_mtimespec.tv_sec += 1 }), ("the rest of its date", { $0.st_mtimespec.tv_nsec ^= 1 }),
			("the second of its change", { $0.st_ctimespec.tv_sec += 1 }), ("the rest of its change", { $0.st_ctimespec.tv_nsec ^= 1 }),
		])
	}
	private func assertMarks(_ marks: [(String, (inout stat) -> Void)]) throws {
		try System.run { room, system in
			for (name, change) in marks {
				try Bench.with { bench in
					let (stage, retirement) = try bench.held(), file = Bench.state(bench.file("Info.plist")).st_ino
					bench.when({ !bench.exists(bench.file("MacOS")) }, [{ system.look = { _, value in if value.st_ino == file { change(&value) } } }])
					room.check(!stage.retire(after: retirement), name)
					system.usual()
					room.check(bench.done && bench.exists(bench.file("Info.plist")), "\(name): the file is still there")
				}
			}
		}
	}

	/// The name shows the file as it was, its number does not: they are not the same file any more.
	func testAFileWhoseNumberTellsOtherRightsIsNotRemoved() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), path = bench.file("Info.plist"), file = Bench.state(path).st_ino
				bench.when({ !bench.exists(bench.file("MacOS")) }, change: 0, [{
					system.look = { name, value in if name.isEmpty && value.st_ino == file { value.st_mode ^= 0o004 } }
				}, { system.usual() }])
				room.check(!stage.retire(after: retirement), "other rights")
				system.usual()
				room.check(bench.done && bench.exists(path), "still there")
			}
		}
	}

	func testARemovalTheDiskDidNotKeepIsNotTheEnd() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let (stage, retirement) = try bench.held()
				system.keep = { .fails(EIO) }
				room.check(!stage.retire(after: retirement), "not kept")
				room.check(!stage.retired(), "not the end")
				room.check(!bench.exists(bench.stage), "removed")
				system.usual()
				room.check(stage.retire(after: retirement), "kept")
				room.check(stage.retired(), "the end")
			}
		}
	}

	/// All went, but the system refused to close a number: this is over for good, so nobody is asked who runs the helper.
	func testARemovalWhoseEndWasRefusedAsksNothingMore() throws {
		try System.run(also: [.close]) { room, system in
			try Bench.with { bench in
				let (stage, retirement) = try bench.held()
				var kept = false, refused = 0
				system.keep = { kept = true; return .usual }
				system.other = { call, _ in
					guard call == .close, kept, refused == 0 else { return .usual }
					refused += 1
					return .fails(EIO)
				}
				room.check(!stage.retire(after: retirement), "refused")
				system.usual()
				room.equal(refused, 1, "one number stays open")
				room.check(!bench.exists(bench.stage), "all went")
				let before = bench.asked
				room.check(!stage.captured() && !stage.retire(after: retirement) && !stage.retired(), "for good")
				room.equal(bench.asked, before, "nobody is asked")
			}
		}
	}

	/// The folder above moved while the file went: what went is not known to be this file, so nothing else goes, ever.
	func testAFolderThatMovedAtTheRemovalStopsTheRestForGood() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), aside = bench.fixture.root.path + "/aside"
				system.removed = { if $0 == "Info.plist" { room.equal(Darwin.rename(bench.app, aside), 0, "moved") } }
				room.check(!stage.retire(after: retirement), "stopped")
				system.usual()
				room.equal(Darwin.rename(aside, bench.app), 0, "back")
				room.check(!stage.captured(), "not held any more")
				room.check(!stage.retire(after: retirement), "for good")
				room.equal(bench.left(), ["", "Helper.app", "Helper.app/Contents"], "what is left")
			}
		}
	}

	/// The stage went while its place was lost: the number of what went is kept, as the only trace of it.
	func testAStageWhosePlaceWasLostAtTheEndIsKeptByItsNumber() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let (stage, retirement) = try bench.held(), numbers = bench.holders(bench.stage), name = URL(fileURLWithPath: bench.stage).lastPathComponent
				let held = Mirror(reflecting: stage).children.first { $0.label == "parent" }?.value as? OwnedVHDReportDescriptor
				guard let place = held?.number else { return room.check(false, "its place") }
				let other = Darwin.open(bench.fixture.root.path, O_RDONLY | O_CLOEXEC)
				var kept: [Int32] = []
				system.removed = {
					if $0 != name { return }
					kept = numbers.filter { fcntl($0, F_GETFD) >= 0 }
					room.equal(dup2(other, place), place, "lost")
				}
				room.check(!stage.retire(after: retirement), "stopped")
				system.usual()
				room.check(!bench.exists(bench.stage), "it went")
				room.check(!kept.isEmpty, "held until then")
				for number in kept { room.check(fcntl(number, F_GETFD) >= 0, "still held") }
			}
		}
	}

	// ==================================
	// ===== The last looks at it =====
	// ==================================

	/// Something is wrong only between the first look at the stage and the first question about its files.
	func testAStageWrongBeforeItsFilesAreHeldIsRefused() throws {
		for part in ["a file", "the rights of the place"] {
			try System.run { room, system in
				try Bench.with { bench in
					let file = Bench.state(bench.file("Info.plist")).st_ino, place = Bench.state(bench.support).st_ino
					var listed = 0, wrong = false, looks = 0
					system.open = { name, _ in
						if name == bench.stage { listed += 1; if listed == 2 { wrong = true } }
						return .usual
					}
					system.look = { _, value in if part == "a file" && wrong && value.st_ino == file { value.st_uid += 1; looks += 1 } }
					system.control = { number, command, _ in
						guard part != "a file", wrong, command == F_GETFD, System.inode(number) == place else { return .usual }
						looks += 1
						return .fails(EIO)
					}
					room.check(!(try bench.captures { bench.always { wrong = false } }), part)
					room.check(looks > 0, "\(part): looked at while it was wrong")
				}
			}
		}
	}

	/// All was held, and the place is wrong during the last look only: the stage's own text is read when it is found,
	/// checked at once, checked before its files are held and checked after.
	func testAPlaceWrongAtTheLastLookIsRefused() throws {
		try System.run { room, system in
			try Bench.with { bench in
				let file = Bench.state(bench.file("Info.plist")).st_ino, place = Bench.state(bench.support).st_ino
				var first: Int32?, read = 0, wrong = false, refused = 0, nodes = 0
				system.read = { number, _, _ in
					guard System.inode(number) == file else { return .usual }
					first = first ?? number
					if number != first { return .usual }
					read += 1
					if read == 4 { wrong = true; nodes = bench.holders(bench.file("Info.plist")).count - 1 }
					return .usual
				}
				system.control = { number, command, _ in
					guard wrong, command == F_GETFD, System.inode(number) == place else { return .usual }
					refused += 1
					return .fails(EIO)
				}
				let held = try bench.captures { bench.publisherMoment = { wrong = false } }
				system.usual()
				room.check(!held, "refused")
				room.check(nodes > 0, "its files were held by then")
				room.equal(refused, 1, "at the last look")
			}
		}
	}

	/// The kernel names another program, by its number or by its birth, only when it is asked for the image.
	func testAnImageOfAnotherNumberIsNotAdmitted() throws { try assertImages([("the number", nil), ("nothing", 0)]) }
	func testAnImageOfAnotherBirthIsNotAdmitted() throws { try assertImages([("the second", 100), ("the rest of the second", 1)]) }
	private func assertImages(_ births: [(String, Int?)]) throws {
		for (name, ticks) in births {
			try System.run { room, system in
				try Bench.with { bench in
					let native = bench.fixture.system.surroundings.system.staticCode, own = getpid(), other = pid_t(4_000_001)
					var armed = false, asked = false
					bench.when({ bench.isHeld(bench.file("Resources")) }, [{ armed = true }])
					// The publisher is looked at before the image is asked for, then once it was compared.
					bench.publisherMoment = { if asked { system.usual() }; asked = armed && !asked }
					bench.fixture.system.surroundings.system.staticCode = {
						if asked {
							if let ticks { system.hear = { Self.later($0, $1, $2, ticks) } } else {
								system.process = { .gives(Int(other)) }
								system.open = { path, flags in
									path.hasPrefix("/proc/\(other)/") ? .gives(Int(Darwin.open(path.replacingOccurrences(of: "\(other)", with: "\(own)"), flags))) : .usual
								}
							}
						}
						return native($0)
					}
					let (_, request, _) = try bench.fixture.meet()
					let stage = try bench.capture(request)
					system.usual()
					room.equal(stage.captured(), ticks == 0, name)
				}
			}
		}
	}
	/// Reads the birth of a process, this many ticks later.
	private static func later(_ number: Int32, _ buffer: UnsafeMutableRawPointer, _ size: Int, _ ticks: Int) -> SystemCall.Answer {
		let count = Darwin.read(number, buffer, size)
		guard count > 0 else { return count == 0 ? .gives(0) : .fails(errno) }
		let text = String(decoding: UnsafeRawBufferPointer(start: buffer, count: count), as: UTF8.self)
		guard let end = text.lastIndex(of: ")") else { return .gives(count) }
		var fields = text[end...].split(separator: " ", omittingEmptySubsequences: false).map(String.init)
		guard fields.count > 20, let birth = Int(fields[20]) else { return .gives(count) }
		fields[20] = String(birth + ticks)
		let changed = Array((String(text[..<end]) + fields.joined(separator: " ")).utf8.prefix(size))
		buffer.copyMemory(from: changed, byteCount: changed.count)
		return .gives(changed.count)
	}
}
#endif
