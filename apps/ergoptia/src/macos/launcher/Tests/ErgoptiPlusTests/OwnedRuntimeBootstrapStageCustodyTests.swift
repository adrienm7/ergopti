// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBootstrapStageCustodyTests.swift

// ==============================================================================
// MODULE: Owned Runtime Bootstrap Stage Custody Tests
// DESCRIPTION:
// The removal of the installer's own copy while something else moves under it.
// Each file is looked at right before it goes: another thread changes one while
// a larger one is being read, or puts another file under a number the removal
// holds. What changed stays, and nothing of anybody else is removed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBootstrapStageCustodyTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Stage = OwnedRuntimeBootstrapStageOwner
	private var parent: URL!
	private var stage: URL { parent.appendingPathComponent(".runtime-installer-stage") }
	private var contents: URL { stage.appendingPathComponent("Helper.app/Contents") }
	/// The removal goes backwards: `z`, then `m`, which takes a while to read, then `a`.
	private var first: String { contents.appendingPathComponent("z").path }
	private var large: String { contents.appendingPathComponent("m").path }
	private var last: String { contents.appendingPathComponent("a").path }

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }

	private func fill(large size: Int = 1) throws {
		XCTAssertEqual(chmod(parent.path, 0o755), 0)
		try? FileManager.default.removeItem(at: stage)
		try FileManager.default.createDirectory(at: contents.appendingPathComponent("Folder"), withIntermediateDirectories: true)
		for (path, count) in [(first, 1), (large, size), (last, 64)] {
			XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data(repeating: 97, count: count)))
			XCTAssertEqual(chmod(path, 0o644), 0)
		}
	}
	private func exists(_ path: String) -> Bool { access(path, F_OK) == 0 }
	private func everything() throws -> Set<String> { Set(try FileManager.default.subpathsOfDirectory(atPath: parent.path)) }
	private static func identity(of path: String) -> stat { var value = stat(); XCTAssertEqual(lstat(path, &value), 0); return value }
	/// The numbers this process holds on a file or folder, in the order it opened them.
	private static func numbers(of wanted: stat) -> [Int32] {
		possibleDescriptors().filter { number in
			var value = stat()
			return fstat(number, &value) == 0 && value.st_ino == wanted.st_ino && value.st_dev == wanted.st_dev
		}
	}
	/// The copy is read twice: first whole, then file by file with the numbers the removal uses.
	private func number(ofRemoved path: String) throws -> Int32 {
		let found = Self.numbers(of: Self.identity(of: path))
		XCTAssertEqual(found.count, 2, path)
		return try XCTUnwrap(found.last)
	}

	/// Another thread that waits for a moment, acts once, and is always waited for.
	private final class Other {
		private let lock = NSLock(), done = DispatchSemaphore(value: 0)
		private var over = false
		init(when moment: @escaping () -> Bool, _ act: @escaping () -> Void) {
			Thread.detachNewThread { [self] in
				while !isOver() { if moment() { act(); break } }
				done.signal()
			}
		}
		private func isOver() -> Bool { lock.lock(); defer { lock.unlock() }; return over }
		func join() { lock.lock(); over = true; lock.unlock(); done.wait() }
	}
	private static let largeSize = 1_000_000
	/// Reading this one's bytes back takes longer than the steps in which a moment after it is looked for, on a fast Mac too.
	private static let slowSize = 16_000_000

	// ===================================================
	// ===== 1.1) A change while the copy is removed =====
	// ===================================================

	/// Removes the copy and makes the change once the first file is gone, again until it came before the large one went.
	private func removeWhile(_ name: String, prepare: () throws -> Void = {}, _ change: @escaping () -> Void) throws {
		for _ in 0..<30 {
			try fill(large: Self.largeSize)
			try prepare()
			var other: Other?, inTime = false
			let first = first, large = large
			let removed = try Stage.fixtureRetire(stage: stage) {
				other = Other(when: { access(first, F_OK) != 0 }, { change(); inTime = access(large, F_OK) == 0 })
			}
			other?.join()
			guard inTime else { continue }
			XCTAssertFalse(removed, name)
			XCTAssertTrue(exists(last), "\(name): what was not removed yet stays")
			return
		}
		XCTFail("\(name): the change never came in time")
	}

	func testAFolderOpenedToOthersMeanwhileStopsTheRemoval() throws {
		let path = parent.path
		try removeWhile("the parent") { chmod(path, 0o777) }
	}

	/// Same rights, same bytes, same dates: only the system's own stamp tells that someone was there.
	func testAFileTouchedMeanwhileStays() throws {
		let path = last
		try removeWhile("the same rights set again") { chmod(path, 0o644) }
	}

	func testAFileGivenASecondNameMeanwhileStays() throws {
		let path = last, name = parent.path + "/second"
		try removeWhile("a second name", prepare: { unlink(name) }, { link(path, name) })
	}

	/// A file written through memory keeps its dates until the system saves it: only its bytes tell.
	func testAFileWrittenThroughMemoryMeanwhileStays() throws {
		var mapped: UnsafeMutablePointer<UInt8>?
		func forget() { if let mapped { munmap(mapped, 64) }; mapped = nil }
		defer { forget() }
		try removeWhile("its first byte", prepare: {
			forget()
			let descriptor = Darwin.open(self.last, O_RDWR)
			defer { Darwin.close(descriptor) }
			let memory = mmap(nil, 64, PROT_READ | PROT_WRITE, MAP_SHARED, descriptor, 0)
			XCTAssertNotEqual(memory, MAP_FAILED)
			mapped = memory?.assumingMemoryBound(to: UInt8.self)
			mapped?[0] = 98
		}, { mapped?[0] = 99 })
	}

	/// The answer says whether everything was given back, not only whether the files are gone.
	func testANumberThatCannotBeClosedIsToldEvenWhenTheFilesAreGone() throws {
		for whole in [true, false] {
			var told = false
			for delay in 0..<40 where !told {
				try fill(large: whole ? Self.largeSize : Self.slowSize)
				var other: Other?, closed = false
				let first = first
				let removed = try Stage.fixtureRetire(stage: stage) {
					let held = Self.numbers(of: Self.identity(of: whole ? self.last : self.large))
					XCTAssertEqual(held.count, 2)
					let number = whole ? held[0] : held[1]
					other = Other(when: { access(first, F_OK) != 0 }, {
						if !whole { usleep(LauncherTimings.testFastPoll.microseconds * UInt32(delay + 1)) }
						closed = Darwin.close(number) == 0
					})
				}
				other?.join()
				// Closed too early, the file could not be read and stays; too late, it was closed already.
				guard closed, !exists(stage.path) else { continue }
				told = true
				XCTAssertFalse(removed, "whole: \(whole)")
			}
			XCTAssertTrue(told, "whole: \(whole)")
		}
	}

	// ==================================================
	// ===== 1.2) Another file under a held number =====
	// ==================================================

	func testAnotherFileUnderAHeldNumberStopsTheRemoval() throws {
		let foreign = parent.appendingPathComponent("foreign")
		let folder = contents.appendingPathComponent("Folder")
		let cases: [(String, String, String)] = [
			("a folder like it", folder.path, foreign.path),
			("the same bytes elsewhere", last, foreign.appendingPathComponent("a").path),
			("the folder of someone else's files", contents.path, foreign.path),
		]
		let files = steadyOpenFileCount()
		for (name, held, instead) in cases {
			try fill()
			try? FileManager.default.removeItem(at: foreign)
			try FileManager.default.createDirectory(at: foreign.appendingPathComponent("Folder"), withIntermediateDirectories: true)
			XCTAssertEqual(chmod(foreign.path, Self.identity(of: folder.path).st_mode & 0o7777), 0)
			for file in ["a", "m", "z"] { try FileManager.default.copyItem(atPath: contents.path + "/" + file, toPath: foreign.path + "/" + file) }
			let removed = try Stage.fixtureRetire(stage: stage) {
				let number = try self.number(ofRemoved: held), other = Darwin.open(instead, O_RDONLY)
				XCTAssertEqual(Darwin.dup2(other, number), number)
				Darwin.close(other)
			}
			XCTAssertFalse(removed, name)
			XCTAssertTrue(exists(held), name)
			XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: foreign.path).sorted(), ["Folder", "a", "m", "z"], name)
		}
		XCTAssertEqual(openFileCount(), files)
	}

	/// Its bytes are what a file is known by: one that cannot be read any more is kept.
	func testAFileThatCannotBeReadAnyMoreStays() throws {
		try fill()
		XCTAssertFalse(try Stage.fixtureRetire(stage: stage) {
			let number = try self.number(ofRemoved: self.last), writing = Darwin.open(self.last, O_WRONLY)
			XCTAssertEqual(Darwin.dup2(writing, number), number)
			Darwin.close(writing)
		})
		XCTAssertTrue(exists(last))
	}

	// ===========================================
	// ===== 1.3) What the system refuses =====
	// ===========================================

	/// The administrator may remove a file from any folder; anyone else needs the right to write there.
	func testAFileThatCannotBeRemovedIsNotToldRemoved() throws {
		try fill()
		let folder = contents.appendingPathComponent("Folder").path, file = folder + "/kept"
		XCTAssertTrue(FileManager.default.createFile(atPath: file, contents: Data([1])))
		XCTAssertEqual(chmod(file, 0o644), 0)
		XCTAssertEqual(chmod(folder, 0o555), 0)
		defer { chmod(folder, 0o755) }
		let administrator = geteuid() == 0
		XCTAssertEqual(try Stage.fixtureRetire(stage: stage), administrator)
		XCTAssertEqual(exists(file), !administrator)
	}

	func testUnusualNamesAreNames() throws {
		try fill()
		for name in ["?", "a?b", "...", "\\"] {
			let path = contents.path + "/" + name
			XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data([1])), name)
			XCTAssertEqual(chmod(path, 0o644), 0)
		}
		XCTAssertTrue(try Stage.fixtureRetire(stage: stage))
		XCTAssertEqual(try everything(), [])
	}

	/// Too few numbers is the system's refusal: never told as a change of the copy, and nothing goes.
	func testTooFewDescriptorsRemoveNothing() throws {
		try fill()
		let before = try everything(), files = steadyOpenFileCount()
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		let next = Darwin.dup(STDIN_FILENO)
		Darwin.close(next)
		var succeeded = false
		for limit in Int(next)...(Int(next) + 80) where !succeeded {
			var tight = former
			tight.rlim_cur = rlim_t(limit)
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &tight), 0)
			let result = Result { try Stage.fixtureRetire(stage: stage) }
			XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &former), 0)
			switch result {
			case let .success(removed): succeeded = true; XCTAssertTrue(removed)
			case let .failure(error):
				XCTAssertNotEqual(error as? OwnedRuntimeInstallFailure, .mutated, "limit \(limit)")
				XCTAssertEqual(try everything(), before, "limit \(limit)")
			}
			XCTAssertEqual(openFileCount(), files, "limit \(limit)")
		}
		XCTAssertTrue(succeeded)
	}

	/// The file shrinks while it is read: it is refused, and its number is given back.
	func testAFileThatShrinksWhileItIsReadIsRefusedAndClosed() throws {
		let files = steadyOpenFileCount()
		for _ in 0..<60 {
			try fill(large: Self.slowSize)
			let large = large, wanted = Self.identity(of: large)
			var inTime = false
			let other = Other(when: { Self.numbers(of: wanted).count == 2 }, { inTime = truncate(large, 10) == 0 && access(large, F_OK) == 0 })
			let result = Result { try Stage.fixtureRetire(stage: stage) }
			other.join()
			XCTAssertEqual(openFileCount(), files)
			// A fast computer may have read and removed the file before it could shrink.
			guard inTime else { continue }
			XCTAssertNotEqual(try? result.get(), true)
			XCTAssertTrue(exists(large))
			if case let .failure(error) = result, error as? OwnedRuntimeInstallFailure == .source { return }
		}
		XCTFail("the file never shrank between its first look and its reading")
	}

	/// The copy's folder may get any number, the smallest too.
	func testANumberZeroIsAsGoodAsAnother() throws {
		let saved = Darwin.dup(STDIN_FILENO)
		XCTAssertGreaterThan(saved, STDERR_FILENO)
		defer { Darwin.dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		var landed = false
		for _ in 0..<30 where !landed {
			Darwin.dup2(saved, STDIN_FILENO)
			try fill(large: Self.largeSize)
			let wanted = Self.identity(of: first), folder = Self.identity(of: stage.path)
			// Once the last file is open the whole copy is, and the removal's own numbers come next.
			let other = Other(when: { !Self.numbers(of: wanted).isEmpty }, { Darwin.close(STDIN_FILENO) })
			let removed = try Stage.fixtureRetire(stage: stage) { landed = Self.numbers(of: folder).contains(STDIN_FILENO) }
			other.join()
			XCTAssertTrue(removed)
			XCTAssertFalse(exists(stage.path))
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD), -1, "it was given back")
		}
		XCTAssertTrue(landed)
	}
#endif
}
