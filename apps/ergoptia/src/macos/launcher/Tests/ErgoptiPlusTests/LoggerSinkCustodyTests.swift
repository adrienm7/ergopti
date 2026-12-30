// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LoggerSinkCustodyTests.swift

// ==============================================================================
// MODULE: Logger Sink Custody Tests
// DESCRIPTION:
// What the logger holds and what it touches: a descriptor numbered zero, a file
// that is not its own, a lock another program keeps, and a socket nobody else
// on the network reaches.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LoggerSinkCustodyTests: XCTestCase {
	private var folder: URL!
	private let day = "2026-12-30"
	private var today: String { kLogUnifiedPrefix + day + kLogFileExtension }
	private var expired: String { kLogUnifiedPrefix + "2001-01-01" + kLogFileExtension }

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func say(_ sink: LoggerRecordSink, _ word: String = "word") -> Bool {
		sink.append(line: word, variant: "info", topics: [], calendarDate: day, operationId: UUID().uuidString)
	}
	private func path(_ name: String, in place: URL? = nil) -> String { (place ?? folder).appendingPathComponent(name).path }
	private func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
	private func isOpen(_ number: Int32) -> Bool { fcntl(number, F_GETFD) >= 0 }

	// MARK: - The first descriptor

	/// Runs `body` while this process has no standard input: zero is then the next number given.
	private func withZeroFree(_ body: () throws -> Void) rethrows {
		let saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
		Darwin.close(STDIN_FILENO)
		defer { dup2(saved, STDIN_FILENO); Darwin.close(saved) }
		try body()
	}

	/// The folder's descriptor is whichever is free after its parents': one of two depths gives it zero.
	private func folderHeldAtZero(_ body: (LoggerRecordSink, URL) throws -> Void) throws {
		var seen = 0
		let inner = folder.appendingPathComponent("inner-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		for place in [folder!, inner] {
			try withZeroFree {
				let sink = LoggerRecordSink()
				XCTAssertTrue(sink.configure(directoryPath: place.path, retentionDays: 7))
				var named = stat(), held = stat()
				XCTAssertEqual(lstat(place.path, &named), 0)
				guard fstat(0, &held) == 0, held.st_ino == named.st_ino, held.st_dev == named.st_dev else { return }
				seen += 1
				try body(sink, place)
			}
		}
		XCTAssertGreaterThan(seen, 0, "no depth gave the folder the first descriptor")
	}

	func testAFolderHeldAtZeroIsWrittenCleanedAndLet() throws {
		try folderHeldAtZero { sink, place in
			XCTAssertTrue(FileManager.default.createFile(atPath: path(expired, in: place), contents: Data()))
			XCTAssertTrue(sink.performDeferredMaintenance())
			XCTAssertFalse(exists(path(expired, in: place)), "an old log is removed")
			XCTAssertTrue(say(sink))
			XCTAssertTrue(exists(path(today, in: place)))
			XCTAssertTrue(sink.settleOwnedResources())
			XCTAssertFalse(isOpen(0))
		}
	}

	func testAFolderHeldAtZeroIsLetForTheNextOne() throws {
		try folderHeldAtZero { sink, place in
			XCTAssertTrue(sink.configure(directoryPath: place.path, retentionDays: 7))
			XCTAssertFalse(isOpen(0))
		}
	}

	func testAFolderHeldAtZeroIsLetWithItsSink() throws {
		func use(_ place: URL) { XCTAssertTrue(LoggerRecordSink().configure(directoryPath: place.path, retentionDays: 7)) }
		let inner = folder.appendingPathComponent("inner")
		try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
		// Whatever this program opens on its first use is open before zero is free.
		use(folder)
		for place in [folder!, inner] {
			withZeroFree {
				use(place)
				XCTAssertFalse(isOpen(0), place.lastPathComponent)
			}
		}
	}

	func testALogAndAScanMayTakeTheFirstDescriptor() throws {
		let sink = LoggerRecordSink()
		XCTAssertTrue(FileManager.default.createFile(atPath: path(expired), contents: Data()))
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		withZeroFree {
			XCTAssertTrue(sink.performDeferredMaintenance())
			XCTAssertFalse(exists(path(expired)))
			XCTAssertTrue(say(sink))
			XCTAssertTrue(isOpen(0), "the log was given the first descriptor")
			XCTAssertTrue(sink.settleOwnedResources())
			XCTAssertFalse(isOpen(0))
		}
	}

	func testTheSocketMayTakeTheFirstDescriptor() throws {
		try withZeroFree {
			let worker = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { _ in }))
			XCTAssertTrue(isOpen(0))
			worker.stop()
			// The socket is closed on its own queue: the input comes back only after that.
			let limit = ProcessInfo.processInfo.systemUptime + 10
			while isOpen(0) && ProcessInfo.processInfo.systemUptime < limit { usleep(LauncherTimings.testFastPoll.microseconds) }
			XCTAssertFalse(isOpen(0))
		}
	}

	// MARK: - What is not its own

	/// A file that is refused is left as it was, its rights included.
	func testARefusedFileKeepsItsRights() throws {
		func mode(_ path: String) -> mode_t { var value = stat(); XCTAssertEqual(lstat(path, &value), 0); return value.st_mode & 0o777 }
		let twice = path("another-name")
		XCTAssertTrue(FileManager.default.createFile(atPath: twice, contents: Data("x".utf8)))
		XCTAssertEqual(chmod(twice, 0o644), 0)
		XCTAssertEqual(link(twice, path(today)), 0)
		let sink = LoggerRecordSink()
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		XCTAssertFalse(say(sink))
		XCTAssertEqual(mode(twice), 0o644, "a file with two names")
		XCTAssertEqual(try String(contentsOfFile: twice, encoding: .utf8), "x")
		XCTAssertEqual(unlink(path(today)), 0)
		XCTAssertEqual(mkfifo(path(today), 0o644), 0)
		XCTAssertEqual(chmod(path(today), 0o644), 0)
		let reader = Darwin.open(path(today), O_RDONLY | O_NONBLOCK)
		defer { Darwin.close(reader) }
		// Another sink: the first one still holds the record it could not write.
		let next = LoggerRecordSink()
		XCTAssertTrue(next.configure(directoryPath: folder.path, retentionDays: 7))
		XCTAssertFalse(say(next))
		XCTAssertEqual(mode(path(today)), 0o644, "a pipe somebody reads")
	}

	/// The year has four figures in a log's name: with five, a far day would be read as an old one.
	func testADayOfAFiveFigureYearIsNoDay() throws {
		let sink = LoggerRecordSink(), far = path(kLogUnifiedPrefix + "10000-01-01" + kLogFileExtension)
		XCTAssertFalse(sink.accepts(line: "a", variant: "info", topics: [], calendarDate: "10000-01-01"))
		XCTAssertTrue(FileManager.default.createFile(atPath: far, contents: Data()))
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		XCTAssertTrue(sink.performDeferredMaintenance())
		XCTAssertTrue(exists(far))
	}

	/// The same descriptor may come to lead elsewhere while the lock is waited for.
	func testAFilePutInItsPlaceWhileTheLockIsAskedIsNotWritten() throws {
		let foreign = path("foreign")
		XCTAssertTrue(FileManager.default.createFile(atPath: foreign, contents: Data("x".utf8), attributes: [.posixPermissions: 0o600]))
		let other = Darwin.open(foreign, O_RDWR | O_APPEND | O_CLOEXEC)
		defer { Darwin.close(other) }
		let sink = LoggerRecordSink(beforeLock: { number, _ in _ = dup2(other, number) })
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		XCTAssertFalse(say(sink))
		XCTAssertEqual(try String(contentsOfFile: foreign, encoding: .utf8), "x")
	}

	/// Once a file could not be closed, a record asks for nothing more, the cleaning of a new day included.
	func testAFailedCloseLeavesTheNextDayAlone() throws {
		var today = Date(timeIntervalSince1970: 1_798_632_000), fails = false
		let sink = LoggerRecordSink(now: { today }, closeOperation: {
			let closed = Darwin.close($0)
			guard fails else { return closed }
			errno = EIO
			return -1
		})
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		XCTAssertTrue(sink.performDeferredMaintenance())
		XCTAssertTrue(say(sink))
		XCTAssertEqual(unlink(path(self.today)), 0)
		fails = true
		// The record goes to a new file; the old one could not be closed, and that stays known.
		XCTAssertTrue(say(sink))
		XCTAssertEqual(sink.ownedCloseError, EIO)
		today.addTimeInterval(48 * 3600)
		XCTAssertFalse(say(sink))
		XCTAssertFalse(sink.performDeferredMaintenance())
	}

	// MARK: - A lock another program keeps

	private func lockToday(_ body: (_ sink: LoggerRecordSink, _ release: @escaping () -> Void) throws -> Void) throws {
		let sink = LoggerRecordSink()
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		XCTAssertTrue(say(sink, "first"))
		let other = Darwin.open(path(today), O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(other) }
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX | LOCK_NB), 0)
		try body(sink) { XCTAssertEqual(ergoptiFlock(other, LOCK_UN), 0) }
	}

	func testALockGivenBackSoonIsWaitedFor() throws {
		try lockToday { sink, release in
			let freed = DispatchSemaphore(value: 0)
			Thread.detachNewThread { usleep(LauncherTimings.testCensusPoll.microseconds); release(); freed.signal() }
			XCTAssertTrue(say(sink, "second"))
			freed.wait()
			XCTAssertEqual(try String(contentsOfFile: path(today), encoding: .utf8), "first\nsecond\n")
		}
	}

	func testAPassOfOneReadIsAPass() {
		XCTAssertEqual(LoggerDatagramWorker.drainReceiveLoop(maximumReads: 1, receive: { .empty }, consume: { _ in }), 1)
	}

	func testALockKeptIsLeftWithoutBurningTheProcessor() throws {
		try lockToday { sink, _ in
			let began = ProcessInfo.processInfo.systemUptime
			let worked = ProcessorTime.ofThisThread { XCTAssertFalse(say(sink, "second")) }
			let lasted = ProcessInfo.processInfo.systemUptime - began
			XCTAssertGreaterThan(lasted, 0.2)
			XCTAssertLessThan(lasted, 2)
			XCTAssertLessThan(worked, lasted / 2)
		}
	}

	// MARK: - The socket

	/// What the drivers write stays on this computer, and no program started later holds the socket.
	func testTheSocketIsOnThisComputerAloneAndIsNotInherited() throws {
		let worker = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { _ in }))
		defer { worker.stop() }
		var found = 0
		for number in 0..<min(getdtablesize(), 4096) {
			var address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
			let named = withUnsafeMutablePointer(to: &address) {
				$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(number, $0, &length) }
			}
			guard named == 0, address.sin_family == sa_family_t(AF_INET), UInt16(bigEndian: address.sin_port) == worker.endpoint.port else { continue }
			found += 1
			XCTAssertEqual(address.sin_addr.s_addr, in_addr_t(INADDR_LOOPBACK).bigEndian)
			XCTAssertEqual(fcntl(number, F_GETFD) & FD_CLOEXEC, FD_CLOEXEC)
		}
		XCTAssertEqual(found, 1)
	}
}
