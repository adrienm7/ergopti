// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeInstallTreeStampTests.swift

// ==============================================================================
// MODULE: Owned Runtime Install Tree Stamp Tests
// DESCRIPTION:
// A folder of a pinned tree whose content changed and whose date was put back,
// the right to run a file that a copy keeps, the folders above a protected tree
// and the descriptor count an exhausted install reports.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimeInstallTreeStampTests: XCTestCase {
	private var parent: URL!

	override func setUpWithError() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: parent) }

	/// Only the system's own change stamp tells: nothing else of the folder differs any more.
	func testAFolderChangedThenGivenItsDateBackIsStillSeen() throws {
		let root = parent.appendingPathComponent("Tree"), folder = root.appendingPathComponent("lib")
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
		let held = try OwnedRuntimeInstallTree(root: root, protected: false)
		XCTAssertNoThrow(try held.verify())
		var before = stat()
		XCTAssertEqual(lstat(folder.path, &before), 0)
		usleep(LauncherTimings.testPoll.microseconds)
		let passing = folder.appendingPathComponent("passing")
		try Data().write(to: passing)
		XCTAssertEqual(unlink(passing.path), 0)
		var times = [before.st_mtimespec, before.st_mtimespec]
		XCTAssertEqual(utimensat(AT_FDCWD, folder.path, &times, 0), 0)
		XCTAssertThrowsError(try held.verify()) {
			XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, .mutated)
		}
	}

	func testACopyKeepsTheRightToRunOfEveryoneElse() throws {
		let source = parent.appendingPathComponent("Source"), destination = parent.appendingPathComponent("Copy")
		try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
		let file = source.appendingPathComponent("tool")
		try Data("x".utf8).write(to: file)
		XCTAssertEqual(chmod(file.path, 0o601), 0)
		try OwnedRuntimeInstallTree(root: source, protected: false).copy(into: destination)
		var copied = stat()
		XCTAssertEqual(lstat(destination.appendingPathComponent("tool").path, &copied), 0)
		XCTAssertEqual(copied.st_mode & 0o7777, 0o645)
	}

	/// A protected tree refuses at the first folder above that another account could change,
	/// before it looks at the folder asked for.
	func testAProtectedTreeJudgesTheFoldersAboveFirst() throws {
		try XCTSkipIf(getuid() == 0, "every folder is the administrator's then")
		let root = parent.appendingPathComponent("Tree")
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
		XCTAssertEqual(chmod(root.path, 0o775), 0)
		OwnedRuntimeInstallTrail.clearLastRefusal()
		XCTAssertThrowsError(try OwnedRuntimeInstallTree(root: root, protected: true)) {
			let cause = OwnedRuntimeInstallTrail.lastRefusal(or: $0)
			XCTAssertTrue(cause.hasPrefix("protection-"), cause)
			XCTAssertNotEqual(cause, "protection-mode-775", "the folder itself is not reached")
		}
	}

	func testAnExhaustionReportsHowManyDescriptorsAreOpen() throws {
		var limit = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &limit), 0)
		let scanned = Int32(clamping: min(limit.rlim_cur, 65_536))
		func opened() -> Int { (0..<scanned).filter { fcntl($0, F_GETFD) != -1 }.count }
		// Another thread of the process may open or close one meanwhile: only a still moment is judged.
		var before = 0, reported = "", after = -1
		for _ in 0..<100 where before != after {
			before = opened()
			reported = OwnedRuntimeDescriptorBudget.errnoDetail(EMFILE)
			after = opened()
		}
		XCTAssertEqual(before, after)
		XCTAssertEqual(reported, "errno-\(EMFILE)-fds-\(before)-of-\(limit.rlim_cur)")
		XCTAssertGreaterThan(before, 0)
	}
}
