// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherLogRefusalTests.swift

// ==============================================================================
// MODULE: Launcher Log Refusal Tests
// DESCRIPTION:
// The launcher's log is written only in this user's own folder and file, never
// waits long behind another writer, and names the step it stopped at. The folder
// a field report names is admitted by the same care.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherLogRefusalTests: XCTestCase {
	private var folder: URL!
	private var steps: [String] = []
	private var log: String { folder.path + "/" + kLauncherLogFileName }
	private var rotated: String { folder.path + "/launcher.1.log" }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("ergopti-launcher-log-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		steps = []
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func note(_ step: String, _ error: Int32) { steps.append("\(step) \(error)") }
	private func write(_ message: String, limit: off_t = LauncherLog.maximumFileBytes, beforeLock: (() -> Void)? = nil) -> Bool {
		LauncherLog.writeForTesting(message, directoryPath: folder.path, beforeLock: beforeLock, onFailure: note, maximumBytes: limit)
	}
	private func text(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }
	/// The messages of a log, without their times.
	private func messages(_ path: String) -> [String] { (text(path) ?? "").split(separator: "\n").map { String($0.split(separator: "]", maxSplits: 1).last ?? "").trimmingCharacters(in: .whitespaces) } }

	func testAFolderThatIsNotTheUsersOwnIsNamed() throws {
		let files = openFileCount()
		func refused(_ path: String, _ step: String, line: UInt = #line) {
			steps = []
			XCTAssertEqual(LauncherLog.openLogDirectory(path, onFailure: note), -1, path, line: line)
			XCTAssertEqual(steps, [step], path, line: line)
		}
		refused("logs", "open-directory \(ENOENT)")
		try Data().write(to: folder.appendingPathComponent("file"))
		refused(folder.path + "/file", "validate-directory \(EINVAL)")
		XCTAssertEqual(symlink(folder.path + "/absent", folder.path + "/link"), 0)
		refused(folder.path + "/link", "open-directory \(ENOENT)")
		let opened = LauncherLog.openLogDirectory(folder.path, onFailure: note)
		XCTAssertGreaterThanOrEqual(opened, 0)
		Darwin.close(opened)
		XCTAssertEqual(openFileCount(), files)
	}

	func testOnlyAPlainFileWithOneNameIsWritten() throws {
		let files = openFileCount()
		let changes: [(String, String, () throws -> Void)] = [
			("a second name", "validate-file \(EINVAL)", { try Data().write(to: URL(fileURLWithPath: self.log)); XCTAssertEqual(link(self.log, self.log + "2"), 0) }),
			("a link", "open-file \(ELOOP)", { XCTAssertEqual(symlink(self.log + "2", self.log), 0) }),
			("a folder", "open-file \(EISDIR)", { XCTAssertEqual(mkdir(self.log, 0o700), 0) }),
			("a pipe nobody reads", "open-file \(ENXIO)", { XCTAssertEqual(mkfifo(self.log, 0o600), 0) }),
		]
		for (name, step, change) in changes {
			steps = []
			try change()
			XCTAssertFalse(write("x"), name)
			XCTAssertEqual(steps, [step], name)
			for path in [log, log + "2"] { try? FileManager.default.removeItem(atPath: path) }
			XCTAssertEqual(openFileCount(), files, name)
		}
		// A pipe somebody reads opens, and is still no log.
		XCTAssertEqual(mkfifo(log, 0o600), 0)
		let reader = open(log, O_RDONLY | O_NONBLOCK)
		steps = []
		XCTAssertFalse(write("x"))
		XCTAssertEqual(steps, ["validate-file \(EINVAL)"])
		Darwin.close(reader); unlink(log)
		XCTAssertTrue(write("x"))
		XCTAssertEqual(chmod(log, 0o666), 0)
		XCTAssertTrue(write("y"))
		var attributes = stat()
		XCTAssertEqual(lstat(log, &attributes), 0)
		XCTAssertEqual(attributes.st_mode & 0o7777, 0o600)
		XCTAssertEqual(messages(log), ["x", "y"])
		XCTAssertEqual(openFileCount(), files)
	}

	func testAWriterHeldUpWaitsBrieflyThenGivesUp() throws {
		XCTAssertTrue(write("first"))
		let other = open(log, O_RDWR)
		defer { Darwin.close(other) }
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX), 0)
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertFalse(write("lost"))
		let waited = ProcessInfo.processInfo.systemUptime - began
		XCTAssertGreaterThanOrEqual(waited, 0.25)
		XCTAssertLessThan(waited, 1.2)
		XCTAssertEqual(steps, ["lock-file \(EWOULDBLOCK)"])
		XCTAssertEqual(messages(log), ["first"])
		// Freed while it waits: the line is written.
		let freed = DispatchSemaphore(value: 0)
		XCTAssertTrue(write("late", beforeLock: {
			Thread.detachNewThread { usleep(LauncherTimings.testFastPoll.microseconds); _ = ergoptiFlock(other, LOCK_UN); freed.signal() }
		}))
		freed.wait()
		XCTAssertEqual(messages(log), ["first", "late"])
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX | LOCK_NB), 0, "nothing keeps the lock")
	}

	func testALogIsTurnedExactlyWhenTheNextLineWouldPassItsLimit() throws {
		XCTAssertTrue(write("one"))
		let line = off_t(try XCTUnwrap(text(log)).utf8.count)
		XCTAssertTrue(write("two", limit: 2 * line))
		XCTAssertNil(text(rotated), "it still fits")
		XCTAssertTrue(write("six", limit: 3 * line - 1))
		XCTAssertEqual(messages(rotated), ["one", "two"])
		XCTAssertEqual(messages(log), ["six"])
		XCTAssertEqual(unlink(log), 0)
		XCTAssertTrue(write("long", limit: 1))
		XCTAssertEqual(messages(rotated), ["one", "two"], "an empty log is never turned")
		XCTAssertEqual(messages(log), ["long"])
		// A name that cannot be taken keeps the line.
		XCTAssertEqual(unlink(rotated), 0)
		XCTAssertEqual(mkdir(rotated, 0o700), 0)
		XCTAssertTrue(write("kept", limit: 1))
		XCTAssertEqual(messages(log), ["long", "kept"])
		XCTAssertEqual(steps, ["rotate-file \(EISDIR)"])
	}

	func testALineGoesToTheFileThatHasTheNameNow() throws {
		XCTAssertTrue(write("one"))
		XCTAssertTrue(write("two", beforeLock: { XCTAssertEqual(rename(self.log, self.rotated), 0) }))
		XCTAssertEqual(messages(rotated), ["one"])
		XCTAssertEqual(messages(log), ["two"])
		XCTAssertTrue(write("three", beforeLock: {
			XCTAssertEqual(unlink(self.log), 0)
			XCTAssertTrue(FileManager.default.createFile(atPath: self.log, contents: nil, attributes: [.posixPermissions: 0o600]))
		}))
		XCTAssertEqual(messages(log), ["three"])
	}

	func testATestNeverWritesOutsideItsOwnFolder() throws {
		XCTAssertTrue(LauncherLog.isValidTestLogDirectory(folder.path))
		let other = folder.deletingLastPathComponent().appendingPathComponent("other-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: other, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		defer { try? FileManager.default.removeItem(at: other) }
		XCTAssertFalse(LauncherLog.isValidTestLogDirectory(other.path))
		XCTAssertFalse(LauncherLog.isValidTestLogDirectory(folder.lastPathComponent))
		XCTAssertFalse(LauncherLog.isValidTestLogDirectory("/ergopti-launcher-log-" + UUID().uuidString))
		for mode: mode_t in [0o750, 0o600] {
			XCTAssertEqual(chmod(folder.path, mode), 0)
			XCTAssertFalse(LauncherLog.isValidTestLogDirectory(folder.path))
			XCTAssertFalse(write("x"))
			XCTAssertEqual(steps.last, "validate-test-directory \(EINVAL)")
		}
		XCTAssertEqual(chmod(folder.path, 0o700), 0)
	}

	func testNothingToWriteIsWritten() {
		XCTAssertTrue(writeLauncherLogData(Data(), descriptor: -1))
		var asked: [Int] = []
		XCTAssertTrue(writeLauncherLogData(Data([1, 2, 3]), descriptor: -1) { _, _, count in asked.append(count); return min(2, count) })
		XCTAssertEqual(asked, [3, 1])
		XCTAssertFalse(writeLauncherLogData(Data([1]), descriptor: -1) { _, _, _ in 0 }, "a write that takes nothing ends")
	}

	// =================================
	// ===== 1.1) Field-run folder =====
	// =================================

	func testAFieldRunNamesACloneOfThisUser() throws {
		let clone = folder.appendingPathComponent("clone"), data = clone.appendingPathComponent(LuaSourceSelection.driverSubpath + "/diagnostics/data")
		let declaration = data.appendingPathComponent("field_run.json")
		func rebuild() throws {
			try? FileManager.default.removeItem(at: clone)
			try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
			try Data("{}".utf8).write(to: declaration)
			XCTAssertEqual(chmod(clone.path, 0o755), 0)
		}
		try rebuild()
		XCTAssertEqual(fieldRunRoot(clone.path), clone.path)
		for path in [nil, "", "clone", clone.path + "/", folder.path + "/./clone", folder.path + "/x/../clone", clone.path + "\n", clone.path + "\0", clone.path + "2"] as [String?] {
			XCTAssertNil(fieldRunRoot(path), path ?? "nil")
		}
		let previous = FileManager.default.currentDirectoryPath
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(folder.path))
		XCTAssertNil(fieldRunRoot("clone"), "a relative path, even one that leads there")
		XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(previous))
		let odd = folder.path + "/clo\nne"
		XCTAssertEqual(rename(clone.path, odd), 0)
		XCTAssertNil(fieldRunRoot(odd))
		XCTAssertEqual(rename(odd, clone.path), 0)
		for (name, change) in [
			("writable by its group", { XCTAssertEqual(chmod(clone.path, 0o775), 0) }), ("writable by all", { XCTAssertEqual(chmod(clone.path, 0o757), 0) }),
			("a link", { XCTAssertEqual(rename(clone.path, clone.path + "2"), 0); XCTAssertEqual(symlink(clone.path + "2", clone.path), 0) }),
			("no declaration", { XCTAssertEqual(unlink(declaration.path), 0) }), ("a folder as declaration", { XCTAssertEqual(unlink(declaration.path), 0); XCTAssertEqual(mkdir(declaration.path, 0o755), 0) }),
			("a linked declaration", { XCTAssertEqual(rename(declaration.path, declaration.path + "2"), 0); XCTAssertEqual(symlink(declaration.path + "2", declaration.path), 0) }),
		] as [(String, () -> Void)] {
			try rebuild()
			change()
			XCTAssertNil(fieldRunRoot(clone.path), name)
			try? FileManager.default.removeItem(atPath: clone.path + "2")
		}
	}
}
#endif
