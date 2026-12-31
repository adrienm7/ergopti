// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTreeMomentTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Tree Moment Tests
// DESCRIPTION:
// Something else happens between two system calls of an install: a file closed
// under its number, a name that leads to another file, a second name, a disk that
// is asked to keep what was copied.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallTreeMomentTests: XCTestCase {
	private typealias Tree = OwnedRuntimeInstallTree
	private typealias Scratch = OwnedRuntimeInstallScratch
	private typealias Scene = OwnedRuntimeInstallSystemScene
	private let unreadable = "protection-acl-read-errno-\(EBADF)"
	private var parent: URL!
	private var root: URL { parent.appendingPathComponent("Tree") }
	private var place: URL { parent.appendingPathComponent("Copy") }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: root.appendingPathComponent("lib"), withIntermediateDirectories: true)
		try Data("text".utf8).write(to: root.appendingPathComponent("lib/text"))
		try Data("main".utf8).write(to: root.appendingPathComponent("main"))
	}
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }
	private func tree() throws -> Tree { try Tree(root: root, protected: false) }
	private func rights(_ path: String) -> mode_t? {
		var value = stat()
		return lstat(path, &value) == 0 ? value.st_mode & 0o7777 : nil
	}

	/// The access list is asked of each file that is held: one that cannot be read admits nothing.
	func testAnAccessListThatCannotBeReadIsARefusal() throws {
		let above = root.pathComponents.count
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			let anchor = try scene.closingAfterEachLook("anchor") { let held = try self.tree(); return { try held.verifyAnchor() } }
			room.equal(anchor, [String](repeating: self.unreadable, count: 1 + above), "the root, then the folders above it")
			// Without protection the whole check does not judge the folders above; the root is looked at from the one it lies in.
			var folders = [String](repeating: "accepted", count: above)
			folders[above - 2] = "mutated"
			let whole = try scene.closingAfterEachLook("verify") { let held = try self.tree(); return { try held.verify() } }
			room.equal(whole, folders + [String](repeating: self.unreadable, count: 4), "the folders above, then each file")
		}
	}

	/// Whatever the process's own mask, nobody else may write to a new folder, at any moment.
	func testAFolderIsNeverOpenToOthersNotEvenAtFirst() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			umask(0)
			let scene = Scene(room)
			var modes = Set<mode_t>(), scratch: Scratch?
			for name in ["", "lib"] {
				let path = name.isEmpty ? self.place.path : self.place.path + "/" + name
				let end = scene.run([.openat, .fchmod, .fstat, .stat], {
					if name.isEmpty { scratch = try Scratch(destination: self.place, protected: false) } else { try scratch?.directory(name) }
				}, turn: { _, _ in
					if let mode = self.rights(path) { modes.insert(mode) }
					return .usual
				})
				room.equal(end.cause, "accepted", name)
			}
			room.equal(modes, [0o755], "the rights of each folder")
		}
	}

	/// A file another program puts in the place of the new folder keeps its own rights.
	func testAForeignFileInTheFoldersPlaceIsNotTouched() throws {
		let foreign = parent.path + "/foreign", folder = place.path + "/lib"
		try Data("user".utf8).write(to: URL(fileURLWithPath: foreign))
		XCTAssertEqual(chmod(foreign, 0o600), 0)
		try AdministratorRoom.run(as: .sameUser) { room in
			let scratch = try Scratch(destination: self.place, protected: false)
			let end = Scene(room).run([.openat], { try scratch.directory("lib") }, turn: { _, _ in
				room.equal([rmdir(folder), Darwin.link(foreign, folder)], [0, 0], "in its place")
				return .usual
			})
			room.equal(end.cause, "cleanupPending", "refused")
			room.equal(self.rights(foreign), 0o600, "its rights")
		}
	}

	func testAFolderWhoseRightsCannotBeSetIsNamed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scratch = try Scratch(destination: self.place, protected: false), files = openFileCount()
			let end = Scene(room).run([.fchmod], { try scratch.directory("lib") }, turn: { _, _ in .fails(EPERM) })
			room.equal(end.cause, "copy-directory-mode-errno-\(EPERM)-lib", "the cause")
			room.equal(openFileCount(), files, "nothing stays open")
		}
	}

	/// A folder that is not one any more when it is opened is named as such.
	func testAFileInAFoldersPlaceIsNotOpened() throws {
		let folder = root.path + "/lib"
		try AdministratorRoom.run(as: .sameUser) { room in
			let end = Scene(room).run([.openat], { _ = try self.tree() }, turn: { _, arguments in
				guard Scene.name(arguments) == "lib" else { return .usual }
				room.equal([Darwin.rename(folder, self.parent.path + "/former"), Darwin.rename(self.root.path + "/main", folder)], [0, 0], "in its place")
				return .usual
			})
			room.equal(end.cause, "source-entry-open-errno-\(ENOTDIR)-lib", "the cause")
		}
	}

	func testAFileThatGoesWhileItsFolderIsReadIsNamed() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let end = Scene(room).run([.stat], { _ = try self.tree() }, turn: { _, arguments in
				if Scene.name(arguments) == "main" { Darwin.unlink(self.root.path + "/main") }
				return .usual
			})
			room.equal(end.cause, "source-entry-stat-errno-\(ENOENT)-main", "the cause")
		}
	}

	/// A second name given to a file between any two looks is never taken for the file as it should be.
	func testASecondNameGivenMeanwhileIsNeverPinned() throws {
		let file = root.path + "/main", second = parent.path + "/second"
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			var taken = 0
			for index in 0..<1_000 {
				Darwin.unlink(second)
				var held: Tree?
				let end = scene.run([.fstat, .stat], at: index, { held = try self.tree() }, turn: { _, _ in
					room.equal(Darwin.link(file, second), 0, "a second name")
					return .usual
				})
				guard end.met else { return room.check(index > 0 && taken < index, "\(taken) of \(index)") }
				guard let held else { continue }
				taken += 1
				room.check(installCause { try held.verify() } != "accepted", "look \(index)")
			}
			room.check(false, "it does not end")
		}
	}

	/// A name that leads elsewhere is refused before anything is made of it.
	func testANameThatLeadsElsewhereIsNotEvenTried() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), making: Set<SystemCall> = [.openat, .mkdirat]
			let usual = scene.number(of: [.openat]) { _ = try Tree(root: self.root, protected: false, includeChildren: false) }
			let itself = scene.number(of: making) { _ = try Scratch(destination: self.root.appendingPathComponent("."), protected: false) }
			room.equal(itself, usual, "only the folder it would lie in is opened")
			let scratch = try Scratch(destination: self.place, protected: false)
			try scratch.file("text", data: Data(), executable: 0)
			for name in ["..", ".", "text/below", "none/below"] {
				room.equal(scene.number(of: making) { try scratch.directory(name) }, 0, "a folder \(name)")
				room.equal(scene.number(of: making) { try scratch.file(name, data: Data(), executable: 0) }, 0, "a file \(name)")
			}
		}
	}

	/// A disk that lists a path, or nothing, in the place of a name does not lead the install out of the folder.
	func testAListedPathIsNoName() throws {
		let folder = root.appendingPathComponent("lib")
		try FileManager.default.createDirectory(at: folder.appendingPathComponent("more"), withIntermediateDirectories: false)
		try Data().write(to: folder.appendingPathComponent("more/file"))
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			for name in ["more/file", ""] {
				var listed = false
				let end = scene.run([.listing], { _ = try Tree(root: folder, protected: false) }, turn: { _, arguments in
					guard !listed, let answer = UnsafeMutableRawPointer(bitPattern: arguments[1]) else { return .gives(0) }
					listed = true
					// A number, the place of the next one, a length of 32, a kind, and the name.
					answer.storeBytes(of: 7, as: UInt64.self)
					answer.storeBytes(of: 32, toByteOffset: 8, as: UInt64.self)
					answer.storeBytes(of: 32, toByteOffset: 16, as: UInt16.self)
					answer.storeBytes(of: 8, toByteOffset: 18, as: UInt8.self)
					(answer + 19).copyMemory(from: Array(name.utf8) + [0], byteCount: name.utf8.count + 1)
					return .gives(32)
				})
				room.equal(end.cause, "source-entry-name", "\(name)")
			}
		}
	}

	/// A file is read in parts; the cause says how far it came.
	func testAReadingThatStopsSaysWhere() throws {
		try Data(repeating: 1, count: 70_000).write(to: root.appendingPathComponent("lib/text"))
		try AdministratorRoom.run(as: .sameUser) { room in
			let end = Scene(room).run([.pread], at: 1, { _ = try self.tree() }, turn: { _, _ in .fails(EIO) })
			room.equal(end.cause, "source-file-read--1-errno-5-at-65536-of-70000", "the cause")
		}
	}

	/// The stage's folder on another disk under the same number is another folder, though its name leads to it.
	func testAStageOnAnotherVolumeIsNotRemoved() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scratch = try Scratch(destination: self.place, protected: false), above = 2 * self.parent.pathComponents.count + 1
			var looks = 0, removed = true
			_ = Scene(room).run([.fstat, .stat], { removed = scratch.retire() }, turn: { call, arguments in
				defer { looks += 1 }
				return looks < above ? .usual : Scene.showing(.volume)(call, arguments)
			})
			room.check(looks > above && !removed, "\(looks) looks")
			room.check(self.rights(self.place.path) != nil, "it is still there")
			room.check(scratch.retire(), "with the usual answers")
		}
	}

	/// Number zero is a number like the others, also for a folder that is lent.
	func testAFolderUnderNumberZeroIsHeldAndLent() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), held = try self.tree()
			let zero: (SystemCall, [Int]) -> SystemCall.Answer = { _, arguments in arguments[1] == Int(F_DUPFD_CLOEXEC) ? .gives(0) : .usual }
			var lent: Int32 = -1
			room.equal(scene.run([.fcntl], { lent = try held.duplicateRootDescriptor() }, turn: zero).cause, "accepted", "lent")
			room.equal(lent, 0, "its number")
			// What is under number zero is not the folder, which is seen by a look at it, not by its number.
			room.equal(scene.run([.fcntl], { _ = try self.tree() }, turn: zero).cause.hasPrefix("source-root-dup"), false, "held")
		}
	}

	/// Each copied file is asked of the disk, then each folder; a tree asks for its folders alone.
	func testACopyIsAskedOfTheDisk() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), held = try self.tree()
			room.equal(scene.number(of: [.fsync]) { try held.synchronize() }, 2, "the folders")
			room.equal(scene.number(of: [.fsync]) { try held.copy(into: self.place) }, 4, "two files and two folders")
		}
	}

	/// A file may hold a quarter of a gibibyte: up to there it is read, and a size above or below nothing is said as it is.
	func testAFileIsReadUpToTheLargestSizeOnly() throws {
		let largest = 268_435_456
		let cases = [(largest, "read--1-errno-\(EIO)-at-0-of-268435456"), (largest + 1, "size-268435457"), (-1, "size--1")]
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room)
			// What a process looks at once is looked at now.
			_ = try self.tree()
			for (size, cause) in cases {
				let end = scene.run([.fstat, .stat, .pread], { _ = try self.tree() }, turn: { call, arguments in
					if call == .pread { return .fails(EIO) }
					return Scene.looking(call, arguments) { look in
						if look.pointee.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) { look.pointee.st_size = off_t(size) }
					}
				})
				room.equal(end.cause, "source-file-" + cause, "a size of \(size)")
			}
		}
	}

	/// Who asks for a copy holds its stage from the start, and can take back what was copied.
	func testTheStageOfACopyIsHandedOver() throws {
		var stage: Scratch?, empty = false
		try tree().copy(into: place, custody: {
			stage = $0
			empty = (try? FileManager.default.contentsOfDirectory(atPath: self.place.path)) == []
		})
		XCTAssertTrue(empty, "before the first file")
		XCTAssertEqual(stage?.retire(), true)
		XCTAssertNil(rights(place.path))
	}

	/// A cause that was told is not told again for the next refusal.
	func testAForgottenRefusalIsNotToldAgain() {
		struct Other: Error {}
		XCTAssertEqual(installCause { _ = try Tree(root: place, protected: false) }, "source-ancestor-stat-errno-\(ENOENT)-Copy")
		XCTAssertNotEqual(OwnedRuntimeInstallTrail.lastRefusal(or: Other()), "untraced-Other()")
		OwnedRuntimeInstallTrail.clearLastRefusal()
		XCTAssertEqual(OwnedRuntimeInstallTrail.lastRefusal(or: Other()), "untraced-Other()")
	}

	// ====================================
	// ===== 1.2) Counting the files =====
	// ====================================

	/// The count of an exhaustion goes as far as the limit, or a fixed way when the limit is not known or far away.
	func testAnExhaustionCountsAsFarAsItMay() throws {
		try AdministratorRoom.run(as: .sameUser) { room in
			let scene = Scene(room), open = (0..<400).filter { fcntl($0, F_GETFD) != -1 }.count
			var detail = "", limit: rlim_t?, extra: Int32 = -1
			func count() -> String {
				_ = scene.run([.limits, .fcntl], { detail = OwnedRuntimeDescriptorBudget.errnoDetail(EMFILE) }, turn: { call, arguments in
					if call == .fcntl { return arguments[0] == Int(extra) ? .gives(0) : .usual }
					guard let limit, let answer = UnsafeMutablePointer<rlimit>(bitPattern: arguments[3]) else { return .fails(EINVAL) }
					answer.pointee = rlimit(rlim_cur: limit, rlim_max: limit)
					return .gives(0)
				})
				return detail
			}
			for (known, last) in [(nil, 4096), (rlim_t(100_000), 65_536), (rlim_t(1000), 1000)] as [(rlim_t?, Int32)] {
				limit = known
				for (number, more) in [(last - 1, 1), (last, 0)] {
					extra = number
					room.equal(count(), "errno-\(EMFILE)-fds-\(open + more)-of-\(known ?? 0)", "number \(number)")
				}
			}
		}
	}
}
#endif
