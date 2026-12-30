// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherLogEdgeTests.swift

// ==============================================================================
// MODULE: Launcher Log Edge Tests
// DESCRIPTION:
// The rarer turns of the launcher's own log: a folder nobody may enter, a file
// that gets the lowest number, and a writer that waits without keeping a
// processor busy.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherLogEdgeTests: XCTestCase {
	private var folder: URL!
	private var steps: [String] = []
	private var log: String { folder.path + "/" + kLauncherLogFileName }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("ergopti-launcher-log-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		steps = []
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func note(_ step: String, _ error: Int32) { steps.append("\(step) \(error)") }

	func testAFolderNobodyMayEnterNamesTheStepAndTheError() throws {
		try XCTSkipIf(geteuid() == 0, "the administrator enters every folder")
		let closed = folder.appendingPathComponent("closed"), logs = closed.appendingPathComponent("logs")
		try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
		XCTAssertEqual(chmod(closed.path, 0), 0)
		defer { XCTAssertEqual(chmod(closed.path, 0o700), 0) }
		XCTAssertEqual(LauncherLog.openLogDirectory(logs.path, onFailure: note), -1)
		XCTAssertEqual(steps, ["open-directory \(EACCES)"])
	}

	/// The system may give a file the number zero, and says nothing of an older error then.
	func testAFileWithTheLowestNumberIsOpenedOnceAndTaken() throws {
		try Data().write(to: URL(fileURLWithPath: log))
		let input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10), file = open(log, O_WRONLY | O_APPEND | O_CLOEXEC)
		XCTAssertGreaterThan(file, 0)
		XCTAssertEqual(dup2(file, STDIN_FILENO), STDIN_FILENO)
		defer { XCTAssertEqual(dup2(input, STDIN_FILENO), STDIN_FILENO); Darwin.close(input); Darwin.close(file) }
		var opened = 0
		let descriptor = LauncherLog.openLogFile(directoryDescriptor: -1, onFailure: note, openFile: { _, _, _, _ in
			opened += 1
			errno = ENOENT
			return STDIN_FILENO
		})
		XCTAssertEqual(descriptor, STDIN_FILENO)
		XCTAssertEqual(opened, 1)
		XCTAssertEqual(steps, [])
	}

	func testAWriterThatWaitsLeavesTheProcessorAlone() throws {
		func write() -> Bool { LauncherLog.writeForTesting("line", directoryPath: folder.path, onFailure: note) }
		func worked() -> Double {
			var time = timespec()
			XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time), 0)
			return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
		}
		XCTAssertTrue(write())
		let other = open(log, O_RDWR | O_CLOEXEC)
		defer { Darwin.close(other) }
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX), 0)
		let before = worked()
		XCTAssertFalse(write())
		XCTAssertLessThan(worked() - before, 0.1, "of the quarter of a second it waits")
		XCTAssertEqual(steps, ["lock-file \(EWOULDBLOCK)"])
	}

	/// A program started meanwhile holds a copy of every file for a while: the log must be free again all the same.
	func testTheLogIsFreeAgainThoughACopyOfItsNumberLives() throws {
		func write(_ beforeLock: (() -> Void)? = nil) -> Bool {
			LauncherLog.writeForTesting("line", directoryPath: folder.path, beforeLock: beforeLock, onFailure: note)
		}
		XCTAssertTrue(write())
		var held = stat(), copies: [Int32] = []
		XCTAssertEqual(lstat(log, &held), 0)
		XCTAssertTrue(write {
			for descriptor in openDescriptors() {
				var file = stat()
				guard fstat(descriptor, &file) == 0, file.st_ino == held.st_ino, file.st_dev == held.st_dev else { continue }
				copies.append(fcntl(descriptor, F_DUPFD_CLOEXEC, 10))
			}
		})
		defer { for copy in copies { Darwin.close(copy) } }
		XCTAssertEqual(copies.count, 1)
		XCTAssertTrue(write())
		XCTAssertEqual(steps, [])
	}
}
#endif
