// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/UninstallWorkerProgramTests.swift

// ==============================================================================
// MODULE: Uninstall Worker Program Tests
// DESCRIPTION:
// Runs the install's retirement shell against a disposable folder with stand-ins
// for launchctl and lsof, and pins how the worker reads the driver's word: an
// interrupting signal, a short time limit, a line that is not the word.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class UninstallWorkerProgramTests: XCTestCase {
	private var root: URL!
	private var owned: URL { root.appendingPathComponent("owned") }

	override func setUpWithError() throws {
		root = try OwnedRuntimeFixtureDirectory.create()
		try FileManager.default.createDirectory(at: owned.appendingPathComponent("Runtime"),
			withIntermediateDirectories: true)
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

	// ===================================
	// ===== 1.1) The stale program ======
	// ===================================

	/// The stale step with every system path moved into the disposable folder and both system tools
	/// replaced. `lsof` answers the given status.
	private func runStale(holderStatus: Int) throws -> Int32 {
		let tool = root.appendingPathComponent("lsof"), launchctl = root.appendingPathComponent("launchctl")
		try Data("#!/bin/sh\nexit \(holderStatus)\n".utf8).write(to: tool)
		try Data("#!/bin/sh\nexit 1\n".utf8).write(to: launchctl)
		for file in [tool, launchctl] { XCTAssertEqual(chmod(file.path, 0o755), 0) }
		let program = OwnedRuntimeUninstall.staleRuntimeProgram()
			.replacingOccurrences(of: "/Library/", with: root.path + "/Library/")
			.replacingOccurrences(of: root.path + OwnedRuntimeUninstall.ownedFolder, with: owned.path)
			.replacingOccurrences(of: "/usr/sbin/lsof", with: "'" + tool.path + "'")
			.replacingOccurrences(of: "/bin/launchctl", with: "'" + launchctl.path + "'")
		// Nothing runs unless every system path was moved.
		XCTAssertEqual(program.components(separatedBy: "/Library/").count,
			program.components(separatedBy: root.path + "/Library/").count)
		XCTAssertFalse(program.contains("/usr/sbin/"))
		let shell = Process()
		shell.executableURL = URL(fileURLWithPath: "/bin/sh")
		shell.arguments = ["-c", "set -eu; " + program + "exit 0"]
		try shell.run()
		shell.waitUntilExit()
		return shell.terminationStatus
	}

	private func exists(_ relative: String) -> Bool {
		var value = stat()
		return lstat(owned.appendingPathComponent(relative).path, &value) == 0
	}

	func testWithNoHolderTheStaleStepRetiresTheLedgersAndTheStagesOnly() throws {
		let stage = ".runtime-install-" + UUID().uuidString
		let helper = ".runtime-installer-" + UUID().uuidString
		for folder in [stage, helper] {
			try FileManager.default.createDirectory(at: owned.appendingPathComponent(folder),
				withIntermediateDirectories: false)
		}
		for ledger in OwnedRuntimeUninstall.staleLedgers { try Data("x".utf8).write(to: owned.appendingPathComponent(ledger)) }
		XCTAssertEqual(try runStale(holderStatus: 1), 0)
		for ledger in OwnedRuntimeUninstall.staleLedgers { XCTAssertFalse(exists(ledger), ledger) }
		XCTAssertFalse(exists(stage))
		XCTAssertFalse(exists("Runtime"))
		XCTAssertTrue(exists(helper), "the shell's own staged helper stays")
	}

	func testAHeldOrUnanswerableLedgerStopsBeforeAnythingIsRemoved() throws {
		let ledger = OwnedRuntimeUninstall.staleLedgers[0]
		try Data("x".utf8).write(to: owned.appendingPathComponent(ledger))
		for status in [0, 2, 127] {
			XCTAssertEqual(try runStale(holderStatus: status), 77, "lsof answered \(status)")
			XCTAssertTrue(exists(ledger))
			XCTAssertTrue(exists("Runtime"))
		}
	}

	func testALinkOrAFolderInALedgersPlaceStopsTheStep() throws {
		let ledger = owned.appendingPathComponent(OwnedRuntimeUninstall.staleLedgers[0])
		let target = root.appendingPathComponent("personal")
		try Data("keep".utf8).write(to: target)
		XCTAssertEqual(symlink(target.path, ledger.path), 0)
		XCTAssertEqual(try runStale(holderStatus: 1), 77)
		XCTAssertTrue(exists("Runtime"))
		XCTAssertEqual(unlink(ledger.path), 0)
		try FileManager.default.createDirectory(at: ledger, withIntermediateDirectories: false)
		XCTAssertEqual(try runStale(holderStatus: 1), 77)
		XCTAssertTrue(exists("Runtime"))
	}

	/// The driver reads the step names out of a failed install, so they are part of the contract.
	func testTheStaleStepNamesItsSteps() {
		let program = OwnedRuntimeUninstall.staleRuntimeProgram()
		XCTAssertTrue(program.hasPrefix("task_step=install_busy; "))
		XCTAssertTrue(program.contains("task_step=former_runtime; "))
		XCTAssertTrue(program.contains("task_step=stale_runtime; "))
		XCTAssertTrue(program.contains("task_step=stale_install; "))
	}

	// =====================================
	// ===== 1.2) The driver's word ========
	// =====================================

	private func receives(_ message: String, seconds: TimeInterval, closing: Bool) throws -> (accepted: Bool, elapsed: TimeInterval) {
		let input = Pipe(), output = Pipe()
		try input.fileHandleForWriting.write(contentsOf: Data(message.utf8))
		if closing { try input.fileHandleForWriting.close() }
		let started = ProcessInfo.processInfo.systemUptime
		let accepted = try UninstallWorker.receivesCommit(input: input.fileHandleForReading.fileDescriptor,
			output: output.fileHandleForWriting, seconds: seconds)
		return (accepted, ProcessInfo.processInfo.systemUptime - started)
	}

	func testAWordAlreadyThereIsReadWithinLessThanASecond() throws {
		XCTAssertTrue(try receives("COMMIT\n", seconds: 0.9, closing: false).accepted)
	}

	func testAWrongLineIsRefusedAtOnceWhileTheDriverStaysOpen() throws {
		for message in ["NO\n", "COMMITX"] {
			let answer = try receives(message, seconds: 20, closing: false)
			XCTAssertFalse(answer.accepted, message)
			XCTAssertLessThan(answer.elapsed, 10, message)
		}
	}

	func testASignalDuringTheWaitDoesNotRefuseTheWord() throws {
		let previous = signal(SIGUSR2) { _ in }
		defer { _ = signal(SIGUSR2, previous) }
		XCTAssertEqual(siginterrupt(SIGUSR2, 1), 0)
		let input = Pipe(), output = Pipe()
		let waiter = pthread_self()
		let written = DispatchSemaphore(value: 0)
		DispatchQueue.global().async {
			for _ in 0..<5 {
				usleep(LauncherTimings.testCensusPoll.microseconds)
				_ = pthread_kill(waiter, SIGUSR2)
			}
			usleep(LauncherTimings.testCensusPoll.microseconds)
			try? input.fileHandleForWriting.write(contentsOf: Data("COMMIT\n".utf8))
			written.signal()
		}
		let accepted = try UninstallWorker.receivesCommit(input: input.fileHandleForReading.fileDescriptor,
			output: output.fileHandleForWriting, seconds: 20)
		written.wait()
		XCTAssertTrue(accepted)
	}

	// ==========================================
	// ===== 1.3) Programs and the bundle =======
	// ==========================================

	func testARunProgramWritesNothingIntoTheWorkersOwnOutput() throws {
		let capture = root.appendingPathComponent("capture").path
		let file = open(capture, O_CREAT | O_WRONLY, 0o600)
		XCTAssertGreaterThanOrEqual(file, 0)
		fflush(nil)
		let saved = (dup(STDOUT_FILENO), dup(STDERR_FILENO))
		dup2(file, STDOUT_FILENO)
		dup2(file, STDERR_FILENO)
		let ran = Result { try UninstallWorker.succeeds("/bin/sh", ["-c", "echo ergopti-out; echo ergopti-err >&2"]) }
		dup2(saved.0, STDOUT_FILENO)
		dup2(saved.1, STDERR_FILENO)
		for descriptor in [saved.0, saved.1, file] { Darwin.close(descriptor) }
		XCTAssertTrue(try ran.get())
		let text = try String(contentsOfFile: capture, encoding: .utf8)
		XCTAssertFalse(text.contains("ergopti-out"))
		XCTAssertFalse(text.contains("ergopti-err"))
	}

	func testAnExecutableThatIsALinkIsNotTheRunningProgram() throws {
		let bundle = root.appendingPathComponent(Identifiers.App.bundle)
		let executable = bundle.appendingPathComponent("Contents/MacOS/\(Identifiers.App.name)")
		try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(),
			withIntermediateDirectories: true)
		XCTAssertEqual(symlink("/bin/sh", executable.path), 0)
		var link = stat()
		XCTAssertEqual(lstat(executable.path, &link), 0)
		let identity = (device: String(link.st_dev), inode: String(link.st_ino))
		XCTAssertThrowsError(try validateUninstallBundle(bundle: bundle, bundleIdentifier: kErgoptiBundleId,
			environment: ["ERGOPTI_LAUNCHER_EXECUTABLE": executable.path, "ERGOPTI_LAUNCHER_DEVICE": identity.device,
				"ERGOPTI_LAUNCHER_INODE": identity.inode], expectedIdentity: identity))
	}

	func testAnErasureThatLeavesNothingRaisesNoError() {
		XCTAssertNoThrow(try UninstallDataErasure.erase(folders: [], home: "/Users/tester", inspect: { _ in nil },
			remove: { _ in XCTFail("nothing is there") }, deleteCredentials: { true }))
	}
}
