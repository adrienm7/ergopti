// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LoggerSinkDebtTests.swift

// ==============================================================================
// MODULE: Logger Sink Debt Tests
// DESCRIPTION:
// What the log sink holds after a write, a lock or a close failed: a half line
// stays locked until it is taken back, a refused file is closed, a folder that
// did not close stops the logger, and retention only deletes its own names.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LoggerSinkDebtTests: XCTestCase {
	private var folder: URL!
	private let day = "2026-08-14"
	private lazy var today = date(day)

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("debt " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func date(_ text: String) -> Date {
		let parts = text.split(separator: "-").map { Int($0)! }
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 14))!
	}
	private func name(_ day: String) -> String { kLogUnifiedPrefix + day + kLogFileExtension }
	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func ready(_ sink: LoggerRecordSink) -> LoggerRecordSink {
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 14))
		return sink
	}
	private func append(_ sink: LoggerRecordSink, _ line: String = "line", id: String = "s:1") -> Bool {
		sink.append(line: line, variant: "info", topics: [], calendarDate: day, operationId: id)
	}
	/// Whether another writer could take the log's lock now.
	private func isFree(_ name: String) -> Bool {
		let descriptor = open(path(name), O_WRONLY)
		defer { Darwin.close(descriptor) }
		return ergoptiFlock(descriptor, LOCK_EX | LOCK_NB) == 0
	}
	/// A write that leaves half its bytes, then fails.
	private func halfWriter(failing: @escaping () -> Bool) -> (Int32, UnsafeRawPointer?, Int) -> Int {
		var torn = false
		return { descriptor, bytes, count in
			guard failing() else { torn = false; return Darwin.write(descriptor, bytes, count) }
			if torn { errno = EIO; return -1 }
			torn = true
			return Darwin.write(descriptor, bytes, count / 2)
		}
	}

	func testAHalfLineStaysLockedUntilItIsTakenBack() throws {
		var writing = false, truncates = false
		let sink = ready(LoggerRecordSink(now: { [today] in today }, writeOperation: halfWriter { !writing },
			truncateOperation: { guard truncates else { errno = EIO; return -1 }; return ftruncate($0, $1) }))
		let files = openFileCount()
		XCTAssertFalse(append(sink))
		XCTAssertFalse(isFree(name(day)))
		XCTAssertFalse(sink.settleOwnedResources(), "the half line is still there")
		XCTAssertFalse(append(sink), "nothing is added beside it")
		XCTAssertEqual(text(name(day)), "li")
		truncates = true
		writing = true
		XCTAssertTrue(append(sink))
		XCTAssertEqual(text(name(day)), "line\n")
		XCTAssertTrue(append(sink, "next", id: "s:2"), "the debt is paid once")
		XCTAssertTrue(isFree(name(day)))
		XCTAssertEqual(openFileCount(), files + 1, "the log alone is kept")
	}

	func testASinkLetGoWithADebtClosesItsFile() {
		let files = openFileCount()
		do {
			let sink = ready(LoggerRecordSink(now: { [today] in today }, writeOperation: halfWriter { true },
				truncateOperation: { _, _ in errno = EIO; return -1 }))
			XCTAssertFalse(append(sink))
		}
		XCTAssertEqual(openFileCount(), files)
		XCTAssertTrue(isFree(name(day)))
	}

	func testAnInterruptedRollbackIsTriedAgain() {
		for interrupted in ["truncate", "synchronize"] {
			var calls = 0
			let sink = ready(LoggerRecordSink(now: { [today] in today }, writeOperation: halfWriter { true },
				truncateOperation: { descriptor, size in
					if interrupted == "truncate" { calls += 1; if calls == 1 { errno = EINTR; return -1 } }
					return ftruncate(descriptor, size)
				},
				synchronizeOperation: { descriptor in
					if interrupted == "synchronize" { calls += 1; if calls == 1 { errno = EINTR; return -1 } }
					return fsync(descriptor)
				}))
			XCTAssertFalse(append(sink), interrupted)
			XCTAssertEqual(calls, 2, interrupted)
			XCTAssertEqual(text(name(day)), "", interrupted)
			XCTAssertTrue(isFree(name(day)), interrupted)
		}
	}

	func testAHeldLineIsDroppedWhenTheSinkIsSettled() {
		var fails = true
		let sink = ready(LoggerRecordSink(now: { [today] in today }, writeOperation: {
			guard !fails else { errno = EIO; return -1 }
			return Darwin.write($0, $1, $2)
		}))
		let files = openFileCount()
		XCTAssertFalse(append(sink, "held"))
		XCTAssertEqual(openFileCount(), files, "a file that refused is not kept open")
		XCTAssertTrue(sink.settleOwnedResources())
		fails = false
		_ = ready(sink)
		XCTAssertEqual(text(name(day)), "")
		XCTAssertTrue(append(sink, "other", id: "s:2"))
	}

	func testALineIsRefusedByALinkMadeAfterItsFileWasOpened() throws {
		var spoil: (String) -> Void = { _ in }
		var waited: [Int32] = []
		let sink = ready(LoggerRecordSink(now: { [today] in today }, beforeLock: { descriptor, file in
			waited.append(descriptor)
			spoil(file)
		}))
		spoil = { XCTAssertEqual(link(self.path($0), self.path("second name")), 0) }
		XCTAssertFalse(append(sink))
		XCTAssertEqual(text(name(day)), "")
		XCTAssertEqual(waited.count, 1)
	}

	func testALockThatCannotBeAskedIsNotWaitedFor() {
		let sink = ready(LoggerRecordSink(now: { [today] in today }, beforeLock: { descriptor, _ in Darwin.close(descriptor) },
			closeOperation: { _ = Darwin.close($0); return 0 }))
		XCTAssertFalse(append(sink))
		XCTAssertLessThan(sink.statistics.lockWaitSeconds, 0.2)
		XCTAssertGreaterThanOrEqual(sink.statistics.lockWaitSeconds, 0)
	}

	func testALockHeldByAnotherIsWaitedForAQuarterOfASecond() throws {
		let sink = ready(LoggerRecordSink(now: { [today] in today }))
		let holder = open(path(name(day)), O_WRONLY | O_CREAT, 0o600)
		defer { Darwin.close(holder) }
		XCTAssertEqual(ergoptiFlock(holder, LOCK_EX | LOCK_NB), 0)
		XCTAssertFalse(append(sink))
		XCTAssertGreaterThan(sink.statistics.lockWaitSeconds, 0.2)
		XCTAssertLessThan(sink.statistics.lockWaitSeconds, 0.9)
	}

	func testAPipeSomeoneReadsIsNeverWritten() {
		XCTAssertEqual(mkfifo(path(name(day)), 0o600), 0)
		let reader = open(path(name(day)), O_RDONLY | O_NONBLOCK)
		defer { Darwin.close(reader) }
		XCTAssertFalse(append(ready(LoggerRecordSink(now: { [today] in today }))))
		var byte: UInt8 = 0
		XCTAssertLessThanOrEqual(read(reader, &byte, 1), 0)
	}

	func testAReplacedLogDoesNotLeaveItsFormerFileOpen() throws {
		let sink = ready(LoggerRecordSink(now: { [today] in today }))
		XCTAssertTrue(append(sink))
		let files = openFileCount()
		XCTAssertEqual(unlink(path(name(day))), 0)
		XCTAssertTrue(append(sink, id: "s:2"))
		XCTAssertEqual(openFileCount(), files)
	}

	func testAFolderThatDoesNotCloseStopsTheChangeOfFolder() throws {
		var closed: [Int32] = [], refuse = false
		let sink = ready(LoggerRecordSink(now: { [today] in today }, closeOperation: {
			closed.append($0)
			let result = Darwin.close($0)
			guard refuse, closed.count == 1 else { return result }
			errno = EIO
			return -1
		}))
		let files = openFileCount()
		refuse = true
		XCTAssertFalse(sink.configure(directoryPath: folder.path, retentionDays: 14))
		XCTAssertEqual(sink.ownedCloseError, EIO)
		XCTAssertEqual(closed.count, 2, "the former folder, then the new one")
		XCTAssertEqual(openFileCount(), files - 1)
		XCTAssertFalse(sink.settleOwnedResources())
		XCTAssertEqual(closed.count, 2, "no number is closed twice")
	}

	func testACloseThatNamesNoReasonStillStopsTheLogger() {
		let sink = ready(LoggerRecordSink(now: { [today] in today }, closeOperation: { _ = Darwin.close($0); errno = 0; return -1 }))
		XCTAssertFalse(sink.settleOwnedResources())
		XCTAssertEqual(sink.ownedCloseError, EIO)
	}

	func testALineOfOneCharacterIsWritten() {
		let sink = ready(LoggerRecordSink(now: { [today] in today }))
		XCTAssertTrue(append(sink, "x"))
		XCTAssertFalse(append(sink, "", id: "s:2"))
		XCTAssertEqual(text(name(day)), "x\n")
	}

	// ================================
	// ===== 1.2) What is kept ========
	// ================================

	func testNothingIsCleanedBeforeAFolderIsChosen() {
		XCTAssertFalse(LoggerRecordSink().performDeferredMaintenance())
	}

	func testTheModelLogKeepsFourteenDaysWithoutAnyOtherChoice() throws {
		let kept = name("2026-07-31"), old = name("2026-07-30")
		for file in [kept, old] { try Data().write(to: folder.appendingPathComponent(file)) }
		let sink = LoggerRecordSink(now: { [today] in today })
		XCTAssertTrue(sink.configureDaemon(directoryPath: folder.path))
		XCTAssertTrue(sink.performDeferredMaintenance())
		XCTAssertTrue(FileManager.default.fileExists(atPath: path(kept)))
		XCTAssertFalse(FileManager.default.fileExists(atPath: path(old)))
	}

	func testOnlyTheExactPrefixesAreDeleted() throws {
		let former = try XCTUnwrap(kRetiredLogPrefixes.first)
		let kept = ["X" + String(former.dropFirst()) + "2020-01-01" + kLogFileExtension,
			"X" + String(kLogUnifiedPrefix.dropFirst()) + "2020-01-01" + kLogFileExtension,
			kLogUnifiedPrefix + "2020-01001" + kLogFileExtension]
		for file in kept { try Data().write(to: folder.appendingPathComponent(file)) }
		let sink = ready(LoggerRecordSink(now: { [today] in today }))
		XCTAssertTrue(sink.performDeferredMaintenance())
		for file in kept { XCTAssertTrue(FileManager.default.fileExists(atPath: path(file)), file) }
		XCTAssertFalse(sink.accepts(line: "x", variant: "info", topics: [], calendarDate: "2020-01001"))
	}
}
