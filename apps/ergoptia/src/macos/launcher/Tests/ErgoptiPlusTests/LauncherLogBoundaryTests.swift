// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LauncherLogBoundaryTests.swift

// ==============================================================================
// MODULE: Launcher Log Boundary Tests
// DESCRIPTION:
// The launcher's own log at its limits: where it stands, how large it may grow,
// which step a refused file names, and that a line the system cannot take is
// reported rather than counted as written.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LauncherLogBoundaryTests: XCTestCase {
	private var folder: URL!
	private var steps: [String] = []
	private var log: String { folder.path + "/" + kLauncherLogFileName }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("ergopti-launcher-log-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		steps = []
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func write(_ message: String, limit: off_t = LauncherLog.maximumFileBytes, beforeLock: (() -> Void)? = nil) -> Bool {
		LauncherLog.writeForTesting(message, directoryPath: folder.path, beforeLock: beforeLock,
			onFailure: { step, _ in self.steps.append(step) }, maximumBytes: limit)
	}
	private func size(_ path: String) -> off_t {
		var file = stat()
		return lstat(path, &file) == 0 ? file.st_size : -1
	}

	func testTheLogStandsInTheUsersLogsBesideTheFatalReport() {
		let file = URL(fileURLWithPath: LauncherLog.filePath)
		XCTAssertEqual(file.lastPathComponent, "launcher.log")
		XCTAssertTrue(file.path.hasPrefix(NSHomeDirectory() + "/Library/Logs/"), file.path)
		let report = URL(fileURLWithPath: LauncherLog.fatalReportPath)
		XCTAssertEqual(report.deletingLastPathComponent().path, file.deletingLastPathComponent().path)
		XCTAssertNotEqual(report.lastPathComponent, file.lastPathComponent)
	}

	func testTheLogHoldsOneMebibyteAndNotOneByteMore() throws {
		XCTAssertTrue(write("x"))
		let line = size(log)
		for (held, turned) in [(1_048_576 - line, false), (1_048_576 - line + 1, true)] {
			XCTAssertEqual(truncate(log, held), 0)
			XCTAssertTrue(write("x"))
			XCTAssertEqual(size(folder.path + "/launcher.1.log"), turned ? held : -1)
			XCTAssertEqual(size(log), turned ? line : 1_048_576)
		}
	}

	func testALogOfOneByteIsTurnedToo() throws {
		try Data("x".utf8).write(to: URL(fileURLWithPath: log))
		XCTAssertTrue(write("next", limit: 1))
		XCTAssertEqual(size(folder.path + "/launcher.1.log"), 1)
	}

	func testALineTheSystemCannotTakeIsReported() throws {
		XCTAssertTrue(write("first"))
		let held = size(log)
		var former = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_FSIZE, &former), 0)
		let signalled = Darwin.signal(SIGXFSZ, SIG_IGN)
		defer {
			XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &former), 0)
			_ = Darwin.signal(SIGXFSZ, signalled)
		}
		var small = former
		// Nothing at all: below a limit in the middle of the line, a Mac writes what still fits.
		small.rlim_cur = 0
		let written = write("second", beforeLock: { XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &small), 0) })
		XCTAssertEqual(setrlimit(RLIMIT_FSIZE, &former), 0)
		XCTAssertFalse(written)
		XCTAssertEqual(steps, ["write-file"])
		XCTAssertEqual(size(log), held)
	}

	func testAFolderThatCannotBeOpenedNamesThatStep() {
		var said: [String] = []
		let descriptor = LauncherLog.openLogDirectory("relative/logs", onFailure: { step, _ in said.append(step) })
		XCTAssertEqual(descriptor, -1)
		XCTAssertEqual(said, ["open-directory"])
	}

	func testAFileThatCannotBeLookedAtNamesThatStep() {
		var said: [String] = []
		let descriptor = LauncherLog.openLogFile(directoryDescriptor: -1, onFailure: { step, _ in said.append(step) },
			openFile: { _, _, _, _ in Int32.max })
		XCTAssertEqual(descriptor, -1)
		XCTAssertEqual(said, ["stat-file"])
	}

	func testAFileOfAnotherUserIsNeverTaken() throws {
		try XCTSkipIf(geteuid() == 0, "the administrator owns the files of the system")
		let files = openFileCount()
		var said: [String] = []
		let descriptor = LauncherLog.openLogFile(directoryDescriptor: -1, onFailure: { step, _ in said.append(step) },
			openFile: { _, _, _, _ in open("/etc/hosts", O_RDONLY) })
		XCTAssertEqual(descriptor, -1)
		XCTAssertEqual(said, ["validate-file"])
		XCTAssertEqual(openFileCount(), files)
	}

	func testNoBytesAreNothingToWrite() {
		XCTAssertTrue(writeLauncherLogData(Data(), descriptor: -1))
	}

	func testAFieldRunIsNeverNamedThroughALink() throws {
		let clone = folder.appendingPathComponent("clone")
		let data = clone.appendingPathComponent(LuaSourceSelection.driverSubpath + "/diagnostics/data")
		try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
		try Data("{}".utf8).write(to: data.appendingPathComponent("field_run.json"))
		XCTAssertEqual(chmod(clone.path, 0o755), 0)
		XCTAssertEqual(fieldRunRoot(clone.path), clone.path)
		let link = folder.path + "/link"
		XCTAssertEqual(symlink(clone.path, link), 0)
		XCTAssertNil(fieldRunRoot(link))
	}
}
#endif
