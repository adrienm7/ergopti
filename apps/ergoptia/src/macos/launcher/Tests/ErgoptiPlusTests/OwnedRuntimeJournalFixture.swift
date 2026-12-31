// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimeJournalFixture.swift

// ==============================================================================
// MODULE: Owned Runtime Journal Fixture
// DESCRIPTION:
// A real folder holding a runtime install in progress: its journal, its stage,
// and the ledger text an interrupted helper would leave.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

/// The program that runs the tests, as the disk names it.
private func findRunningProgram() -> stat? {
	guard let path = OwnedRuntimePublisherIdentity.Surroundings().executable()?.path else { return nil }
	var value = stat()
	return stat(path, &value) == 0 ? value : nil
}
private let runningProgram = findRunningProgram()
/// Whether this number is the running program. On a Mac each code object of Security keeps it open for as long as
/// that object lives, and closes it itself: no owner under test answers for it.
func isRunningProgram(_ descriptor: Int32) -> Bool {
	var value = stat()
	guard let runningProgram, fstat(descriptor, &value) == 0 else { return false }
	return value.st_dev == runningProgram.st_dev && value.st_ino == runningProgram.st_ino
}
/// Every number this process may hold a file under. On a Mac all the tests of a part share one process, where the
/// numbers in use go past the first hundreds.
func possibleDescriptors() -> Range<Int32> { 0..<min(getdtablesize(), 4096) }
/// The files, folders, pipes and sockets this process holds: the same when nothing stayed open.
/// The timers and queues of the system's own libraries are left out: they open once, at any moment.
func openDescriptors() -> Set<Int32> {
	Set(possibleDescriptors().filter { descriptor in
		var value = stat()
		return fstat(descriptor, &value) == 0 && value.st_mode & mode_t(S_IFMT) != 0 && !isRunningProgram(descriptor)
	})
}
private let systemQueues: Void = {
	let ready = DispatchSemaphore(value: 0), timer = DispatchSource.makeTimerSource()
	timer.schedule(deadline: .now())
	timer.setEventHandler { ready.signal() }
	timer.resume()
	ready.wait()
	timer.cancel()
}()
/// Lets the system's own queues open their files now, for a test that needs one exact number to stay free: in a process
/// that just started they would take it at any moment.
func openSystemQueues() { _ = systemQueues }
/// How many they are.
func openFileCount() -> Int { openDescriptors().count }
/// How many looks in a row must find the same files before they count as settled.
private let kSteadyLooks = 40
/// The files open once the process that just started, or the test before, has closed its own passing ones: a
/// stopped guardian lets go of the folder it watched some milliseconds after it answered.
func steadyOpenFileCount() -> Int {
	let deadline = ProcessInfo.processInfo.systemUptime + 5
	var count = openFileCount(), looks = 0
	while looks < kSteadyLooks && ProcessInfo.processInfo.systemUptime < deadline {
		usleep(LauncherTimings.testFastPoll.microseconds)
		let now = openFileCount()
		looks = now == count ? looks + 1 : 0
		count = now
	}
	return count
}
/// Fails unless the files open now come back to this count: a queue lets go of its last block just after its answer.
func assertOpenFiles(comeBackTo count: Int, _ message: String, line: UInt = #line, file: StaticString = #filePath) {
	let deadline = ProcessInfo.processInfo.systemUptime + 5
	while openFileCount() != count && ProcessInfo.processInfo.systemUptime < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
	XCTAssertEqual(openFileCount(), count, message, file: file, line: line)
}

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
final class OwnedRuntimeJournalFixture {
	let parent: URL
	let stage = ".runtime-install-" + UUID().uuidString
	var ledger: URL { parent.appendingPathComponent(".runtime-install-journal") }
	var stageURL: URL { parent.appendingPathComponent(stage) }

	init() throws { parent = try OwnedRuntimeFixtureDirectory.create() }
	deinit { try? FileManager.default.removeItem(at: parent) }

	private func withDescriptor(_ url: URL, _ body: (Int32) throws -> Void) throws {
		let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
		XCTAssertGreaterThanOrEqual(descriptor, 0, url.path)
		defer { Darwin.close(descriptor) }
		try body(descriptor)
	}

	func makeFolder(_ relative: String = "") throws {
		let url = relative.isEmpty ? stageURL : stageURL.appendingPathComponent(relative)
		try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
			attributes: [.posixPermissions: 0o755])
	}

	func makeFile(_ relative: String, mode: Int = 0o644) throws {
		let url = stageURL.appendingPathComponent(relative)
		try Data(relative.utf8).write(to: url)
		try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
	}

	func recordRoot(in journal: OwnedRuntimeInstallJournal) throws {
		try withDescriptor(stageURL) { try journal.recordRoot(name: stage, descriptor: $0) }
	}

	func record(_ relative: String, in journal: OwnedRuntimeInstallJournal) throws {
		try withDescriptor(stageURL.appendingPathComponent(relative)) {
			try journal.recordCreated(relative: relative, descriptor: $0)
		}
	}

	/// A journal that recorded a stage holding a folder, a file inside it and a file beside it.
	func begin() throws -> OwnedRuntimeInstallJournal {
		let journal = try OwnedRuntimeInstallJournal.fixtureCreate(parent: parent)
		try makeFolder()
		try recordRoot(in: journal)
		try makeFolder("App")
		try record("App", in: journal)
		for file in ["App/main", "receipt"] {
			try makeFile(file)
			try record(file, in: journal)
		}
		return journal
	}

	func lines() throws -> [String] {
		try String(contentsOf: ledger, encoding: .utf8).components(separatedBy: "\n").dropLast()
	}

	func writeLedger(_ text: String) throws {
		try Data(text.utf8).write(to: ledger)
		XCTAssertEqual(chmod(ledger.path, 0o600), 0)
	}

	func recover() throws -> OwnedRuntimeInstallJournal {
		try OwnedRuntimeInstallJournal.fixtureRecover(parent: parent)
	}

	func contents() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: parent.path).sorted() }
}

/// Asserts the exact refusal a journal operation throws.
func assertJournalRefuses(_ expected: OwnedRuntimeInstallFailure, _ name: String = "",
						  line: UInt = #line, _ body: () throws -> Void) {
	XCTAssertThrowsError(try body(), name, line: line) {
		XCTAssertEqual($0 as? OwnedRuntimeInstallFailure, expected, name, line: line)
	}
}
#endif
