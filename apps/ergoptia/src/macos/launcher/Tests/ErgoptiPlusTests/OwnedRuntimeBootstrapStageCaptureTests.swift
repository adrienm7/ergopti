// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeBootstrapStageCaptureTests.swift

// ==============================================================================
// MODULE: Owned Runtime Bootstrap Stage Capture Tests
// DESCRIPTION:
// The installer's own copy is read twice before anything is removed: once whole,
// then file by file. What changes between the two is refused for what it became,
// not only for having changed, and nothing goes.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeBootstrapStageCaptureTests: XCTestCase {
#if ERGOPTI_GUARDIAN_TEST_SUPPORT
	private typealias Failure = OwnedRuntimeInstallFailure
	private var parent: URL!
	private var stage: URL { parent.appendingPathComponent(".runtime-installer-stage") }
	private var contents: URL { stage.appendingPathComponent("Helper.app/Contents") }
	/// Read in this order: the first takes a while, the change comes to one of the others meanwhile.
	private var large: String { contents.appendingPathComponent("large").path }
	private var small: String { contents.appendingPathComponent("small").path }
	private var folder: String { contents.appendingPathComponent("tail").path }

	override func setUpWithError() throws {
		parent = try OwnedRuntimeFixtureDirectory.create()
		XCTAssertEqual(chmod(parent.path, 0o755), 0)
	}
	override func tearDownWithError() throws { if let parent { try FileManager.default.removeItem(at: parent) } }

	private func write(_ path: String, _ count: Int) {
		XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data(repeating: 97, count: count)))
		XCTAssertEqual(chmod(path, 0o644), 0)
	}
	private func fill(large size: Int = 1_000_000) throws {
		try? FileManager.default.removeItem(at: stage)
		try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
		write(large, size)
		write(small, 1)
	}
	/// Whether this process holds the file twice: the second reading has begun it.
	private static func isReadAgain(_ wanted: stat, below limit: Int32) -> Bool {
		(Int32(0)..<limit).filter { number in
			var value = stat()
			return fstat(number, &value) == 0 && value.st_ino == wanted.st_ino && value.st_dev == wanted.st_dev
		}.count == 2
	}
	/// What the reading answers when the change comes while the large file is read again.
	private func answer(below limit: Int32 = 256, _ change: @escaping () -> Void) throws -> Failure? {
		var wanted = stat()
		XCTAssertEqual(lstat(large, &wanted), 0)
		let over = NSLock(), done = DispatchSemaphore(value: 0)
		over.lock()
		Thread.detachNewThread {
			var changed = false
			while !over.try() {
				if !changed, Self.isReadAgain(wanted, below: limit) { change(); changed = true }
			}
			over.unlock()
			done.signal()
		}
		let result = Result { try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage) }
		over.unlock()
		done.wait()
		guard case let .failure(error) = result else { return nil }
		return try XCTUnwrap(error as? Failure)
	}

	/// Allows this many files at once, and gives back what to restore.
	private func allow(_ files: rlim_t) -> rlimit {
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &former), 0)
		var wide = former
		wide.rlim_cur = files
		XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &wide), 0)
		return former
	}
	private func addFiles(_ count: Int) {
		for number in 0..<count {
			XCTAssertEqual(Darwin.close(Darwin.open(folder + "/\(number)", O_CREAT | O_WRONLY, 0o644)), 0)
		}
	}

	// ===============================================
	// ===== 1.1) Refused for what it has become =====
	// ===============================================

	func testAFileChangedBetweenTheTwoReadingsIsRefusedForWhatItIs() throws {
		let path = small, second = parent.path + "/second"
		let cases: [(String, Failure, () -> Void)] = [
			("others may write it", .protection, { chmod(path, 0o666) }),
			("it is no file any more", .source, { unlink(path); mkfifo(path, 0o644) }),
			("it has a second name", .source, { link(path, second) }),
			// Nothing is closed to the administrator, who only sees that it changed.
			("it cannot be opened any more", geteuid() == 0 ? .mutated : .source, { chmod(path, 0) }),
			("it is larger than any file of the installer", .source, { truncate(path, 268_435_457) }),
		]
		for (name, expected, change) in cases {
			var seen: [Failure?] = []
			for _ in 0..<40 where seen.last != expected {
				unlink(second)
				try fill()
				seen.append(try answer(change))
				// Too late, the change is only seen by the last look at the whole.
				XCTAssertTrue([expected, .mutated].contains(try XCTUnwrap(seen.last)), name)
				XCTAssertEqual(access(large, F_OK), 0, name)
			}
			XCTAssertEqual(seen.last, expected, name)
		}
	}

	/// A file added meanwhile counts: the copy has at most 4096 files and folders.
	func testAFileTooManyBetweenTheTwoReadingsIsRefused() throws {
		var former = allow(9000)
		defer { setrlimit(RLIMIT_NOFILE, &former) }
		try fill()
		// The stage, its application, its contents, the two files and the folder are six.
		addFiles(4090)
		let added = folder + "/more"
		var seen: Failure?
		for _ in 0..<5 where seen != .source {
			unlink(added)
			seen = try answer(below: 9000) { Darwin.close(Darwin.open(added, O_CREAT | O_WRONLY, 0o644)) }
		}
		XCTAssertEqual(seen, .source)
	}

	// =================================================
	// ===== 1.2) What was held, once all is gone =====
	// =================================================

	/// Everything was removed, but a number of the folder above could not be given back: that is told.
	/// The many files leave time to close it first, while theirs are being given back.
	func testANumberOfTheFolderAboveThatCannotBeClosedIsTold() throws {
		var former = allow(2000), folderAbove = stat()
		defer { setrlimit(RLIMIT_NOFILE, &former) }
		XCTAssertEqual(lstat(parent.path, &folderAbove), 0)
		let path = stage.path
		for (name, index) in [("the way to it", 0), ("itself", 1), ("the one to remove from", 3)] {
			for _ in 0..<3 {
				try fill(large: 1)
				addFiles(500)
				let done = DispatchSemaphore(value: 0)
				var closed = false
				let removed = try OwnedRuntimeBootstrapStageOwner.fixtureRetire(stage: stage) {
					let held = (Int32(0)..<2000).filter { number in
						var value = stat()
						return fstat(number, &value) == 0 && value.st_ino == folderAbove.st_ino && value.st_dev == folderAbove.st_dev
					}
					XCTAssertEqual(held.count, 4)
					let number = held[index]
					Thread.detachNewThread {
						while access(path, F_OK) == 0 {}
						closed = Darwin.close(number) == 0
						done.signal()
					}
				}
				done.wait()
				XCTAssertEqual(access(path, F_OK), -1)
				XCTAssertNotEqual(removed, closed, name)
			}
		}
	}
#endif
}
