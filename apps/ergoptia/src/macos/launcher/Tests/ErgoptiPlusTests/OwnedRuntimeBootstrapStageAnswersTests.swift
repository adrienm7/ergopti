// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBootstrapStageAnswersTests.swift

// ==============================================================================
// MODULE: Owned Runtime Bootstrap Stage Answers Tests
// DESCRIPTION:
// The installer's own copy is read and removed on a system that answers as the test
// says: a file that is another one at its second look, a disk that fails once, a
// reading cut short. What is not the copy that was read is never removed, and what
// could not be done is told.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBootstrapStageAnswersTests: XCTestCase {
	private typealias Failure = OwnedRuntimeInstallFailure

	/// Follows the second reading of the copy, file by file, and its removal: the first one goes by other numbers.
	private final class Watch {
		static let file = "note", size = 6
		let stage: String
		/// What an answer does, for a file or folder by its name; nothing is changed by default.
		var beforeOpening: (String) -> Void = { _ in }
		var named: (String, inout stat) -> Void = { _, _ in }, held: (String, inout stat) -> Void = { _, _ in }
		var protection: (String) -> Int32 = { _ in 0 }
		var reading: (_ place: UnsafeMutableRawPointer, _ count: Int, _ from: Int) -> SystemCall.Answer = { _, _, _ in .usual }
		var closing: (Int) -> Int32 = { _ in 0 }, saving: Int32 = 0
		/// The answer to every look between the list of the copy and its second reading.
		var between: Int32 = 0
		private(set) var removes = false, reads = 0, closes = 0
		private var numbers: [Int: String] = [:], list = -1, isBetween = false, copies = 0

		init(stage: String) { self.stage = stage }
		func startRemoving() { removes = true }
		private static func text(_ address: Int) -> String { UnsafePointer<CChar>(bitPattern: address).map { String(cString: $0) } ?? "" }
		private static func given(_ result: Int32) -> SystemCall.Answer { result < 0 ? .fails(errno) : .gives(Int(result)) }

		func answer(_ call: SystemCall, _ arguments: [Int]) -> SystemCall.Answer {
			let number = arguments[0], name = numbers[number]
			switch call {
			case .fcntl where arguments[1] == Int(F_DUPFD_CLOEXEC):
				// The third number is the one the second reading starts from: its folder above.
				let copy = fcntl(Int32(number), F_DUPFD_CLOEXEC, Int32(arguments[2]))
				numbers = [Int(copy): ""]
				copies += 1
				return Self.given(copy)
			case .fcntl where arguments[1] == Int(F_GETFD):
				let error = copies == 3 ? name.map(protection) ?? 0 : 0
				return error == 0 ? .usual : .fails(error)
			case .openat:
				let path = Self.text(arguments[1])
				if name != nil, copies == 3 { beforeOpening(path) }
				let opened = Darwin.openat(Int32(truncatingIfNeeded: number), path, Int32(truncatingIfNeeded: arguments[2]))
				if name != nil, copies == 3 { numbers[Int(opened)] = path }
				if copies == 3, path == stage, list < 0 { list = Int(opened) }
				return Self.given(opened)
			case .stat, .fstat: return look(call, arguments, name)
			case .pread where name == Self.file:
				reads += 1
				guard let place = UnsafeMutableRawPointer(bitPattern: arguments[1]) else { return .usual }
				return reading(place, arguments[2], arguments[3])
			case .close:
				numbers[number] = nil
				if number == list { isBetween = true }
				defer { if removes { closes += 1 } }
				let error = removes ? closing(closes) : 0
				return error == 0 ? .usual : .fails(error)
			case .fsync: return saving == 0 ? .usual : .fails(saving)
			default: return .usual
			}
		}
		private func look(_ call: SystemCall, _ arguments: [Int], _ name: String?) -> SystemCall.Answer {
			guard copies == 3 else { return .usual }
			var value = stat()
			if call == .stat, name != nil {
				isBetween = false
				let path = Self.text(arguments[1])
				guard fstatat(Int32(arguments[0]), path, &value, AT_SYMLINK_NOFOLLOW) == 0 else { return .fails(errno) }
				named(path, &value)
				UnsafeMutablePointer<stat>(bitPattern: arguments[2])?.pointee = value
				return .gives(0)
			}
			if isBetween, between != 0 { return .fails(between) }
			guard call == .fstat, let name else { return .usual }
			guard fstat(Int32(arguments[0]), &value) == 0 else { return .fails(errno) }
			held(name, &value)
			UnsafeMutablePointer<stat>(bitPattern: arguments[1])?.pointee = value
			return .gives(0)
		}
	}
	private typealias Answer = (watch: Watch, removed: Bool?, refusal: Failure?)
	/// Reads and removes a new copy for each watch, in one room.
	private func watched(_ body: @escaping (AdministratorRoom, _ retire: @escaping ((Watch) -> Void) throws -> Answer) throws -> Void) throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let parent = try OwnedRuntimeFixtureDirectory.create()
			let stage = parent.appendingPathComponent(".runtime-installer-stage"), file = stage.path + "/Helper.app/" + Watch.file
			var current: Watch?
			let calls: [SystemCall] = [.fcntl, .openat, .stat, .fstat, .pread, .close, .fsync]
			room.answers(calls) { call, arguments in current?.answer(call, arguments) ?? .usual }
			try body(room) { change in
				try? FileManager.default.removeItem(at: stage)
				try FileManager.default.createDirectory(atPath: stage.path + "/Helper.app", withIntermediateDirectories: true)
				room.check(FileManager.default.createFile(atPath: file, contents: Data(repeating: 97, count: Watch.size)), "its file")
				room.equal(chmod(file, 0o644), 0, "its rights")
				let watch = Watch(stage: stage.path)
				change(watch)
				current = watch
				defer { current = nil }
				do { return (watch, try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage) { watch.startRemoving() }, nil) }
				catch { return (watch, nil, error as? Failure) }
			}
		}
	}

	// =================================
	// ===== 1.1) Another file =====
	// =================================

	private static let changes: [(String, (inout stat) -> Void)] = [
		("its account", { $0.st_uid += 1 }), ("its group", { $0.st_gid += 1 }), ("its rights", { $0.st_mode ^= 0o100 }), ("its names", { $0.st_nlink = 2 }),
		("its size", { $0.st_size += 1 }), ("the second it was written", { $0.st_mtimespec.tv_sec += 1 }),
		("the moment it was written", { $0.st_mtimespec.tv_nsec ^= 1 }), ("the second it changed", { $0.st_ctimespec.tv_sec += 1 }),
		("the moment it changed", { $0.st_ctimespec.tv_nsec ^= 1 }), ("its number", { $0.st_ino += 1 }), ("its volume", { $0.st_dev += 1 })
	]

	func testAFileOpenedAfterItsLookIsTheOneThatWasLookedAt() throws {
		try watched { room, retire in
			for (what, change) in Self.changes {
				let answer = try retire { watch in watch.held = { name, value in if name == Watch.file { change(&value) } } }
				room.equal(answer.refusal, .mutated, what)
			}
		}
	}

	func testAFileThatIsNoLongerTheOneReadIsNotRemoved() throws {
		try watched { room, retire in
			for (what, change) in Self.changes {
				for byName in [false, true] {
					let answer = try retire { watch in
						let changed: (String, inout stat) -> Void = { [unowned watch] name, value in if watch.removes, name == Watch.file { change(&value) } }
						if byName { watch.named = changed } else { watch.held = changed }
					}
					room.equal(answer.removed, false, what)
					room.equal(access(answer.watch.stage + "/Helper.app/" + Watch.file, F_OK), 0, "\(what): it stays")
				}
			}
		}
	}

	func testAFolderThatBecameAFileIsNotOpened() throws {
		try watched { room, retire in
			let answer = try retire { watch in
				watch.beforeOpening = { [stage = watch.stage] name in
					guard name == "Helper.app" else { return }
					_ = Darwin.rename(stage + "/Helper.app", stage + "/gone")
					_ = Darwin.close(Darwin.open(stage + "/Helper.app", O_WRONLY | O_CREAT, 0o644))
				}
			}
			room.equal(answer.refusal, .source, "a file is opened as no folder")
		}
	}

	/// The whole copy is looked at once more right before each file is: a disk that fails then is not trusted.
	func testAFailureBetweenTheListAndTheSecondReadingIsSeen() throws {
		try watched { room, retire in
			room.equal(try retire { $0.between = EIO }.refusal, .mutated, "the disk failed once")
			room.equal(try retire { _ in }.removed, true, "a disk that never fails")
		}
	}

	func testAFileWhoseProtectionCannotBeReadIsRefused() throws {
		try watched { room, retire in
			room.equal(try retire { $0.protection = { $0 == Watch.file ? EBADF : 0 } }.refusal, .protection, "when it is read")
			let answer = try retire { watch in watch.protection = { [unowned watch] in watch.removes && $0 == Watch.file ? EBADF : 0 } }
			room.equal(answer.removed, false, "when it is removed")
			room.equal(access(answer.watch.stage + "/Helper.app/" + Watch.file, F_OK), 0, "it stays")
		}
	}

	// ================================
	// ===== 1.2) Its content =====
	// ================================

	func testOnlyASizeWithinTheLimitIsRead() throws {
		try watched { room, retire in
			for (size, isRead) in [(-1, false), (268_435_456, true), (268_435_457, false)] {
				let answer = try retire { watch in
					let change: (String, inout stat) -> Void = { name, value in if name == Watch.file { value.st_size = off_t(size) } }
					watch.named = change
					watch.held = change
					watch.reading = { _, _, _ in .fails(EIO) }
				}
				room.equal(answer.refusal, .source, "size \(size)")
				room.equal(answer.watch.reads, isRead ? 1 : 0, "readings of a file of size \(size)")
			}
		}
	}

	func testAReadingCutShortIsTakenUpWhereItStopped() throws {
		try watched { room, retire in
			let answer = try retire { watch in
				watch.reading = { [unowned watch] place, count, from in
					room.check(count + from <= Watch.size, "asked for \(count) from \(from): only what is left has a place")
					if watch.reads == 1 { return .fails(EINTR) }
					guard watch.reads < 100 else { return .fails(EIO) }
					memset(place, 97, 1)
					return .gives(1)
				}
			}
			room.equal(answer.removed, true, "it was read whole, byte after byte")
			room.equal(answer.watch.reads, 1 + 2 * Watch.size, "readings")
			let cut = try retire { watch in
				watch.reading = { [unowned watch] _, _, _ in watch.reads == 1 ? .fails(EINTR) : watch.reads < 5 ? .gives(0) : .fails(EIO) }
			}
			room.equal(cut.refusal, .source, "it ends too early")
			room.equal(cut.watch.reads, 2, "the end is not asked for again")
		}
	}

	// ==================================
	// ===== 1.3) What is told =====
	// ==================================

	func testARemovalTheDiskDidNotKeepIsTold() throws {
		try watched { room, retire in
			let answer = try retire { $0.saving = EIO }
			room.equal(answer.removed, false, "not saved")
			room.equal(access(answer.watch.stage, F_OK), -1, "though it is gone")
		}
	}

	func testEachNumberThatCannotBeClosedIsTold() throws {
		try watched { room, retire in
			let all = try retire { _ in }
			room.equal(all.removed, true, "all closed")
			room.check(all.watch.closes > 0, "numbers were closed")
			for failing in 0..<all.watch.closes {
				room.equal(try retire { $0.closing = { $0 == failing ? EIO : 0 } }.removed, false, "number \(failing) of \(all.watch.closes)")
			}
		}
	}
}
#endif
