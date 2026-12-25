// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LoggerSinkFileTests.swift

// ==============================================================================
// MODULE: Logger Sink File Tests
// DESCRIPTION:
// The files the logger writes and deletes in the user's folder: a file that is
// not its own is never written nor removed, a line another program holds back is
// written once later, and every opened file is closed.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LoggerSinkFileTests: XCTestCase {
	private var folder: URL!
	private let day = "2026-08-14"
	private lazy var today = date(day)

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("logs " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func date(_ text: String, hour: Int = 14) -> Date {
		let parts = text.split(separator: "-").map { Int($0)! }
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: hour))!
	}
	private func name(_ day: String, errors: Bool = false) -> String { (errors ? kLogErrorsPrefix : kLogUnifiedPrefix) + day + kLogFileExtension }
	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func text(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }
	private func contents() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

	private func ready(_ sink: LoggerRecordSink? = nil, retention: Int = 14) -> LoggerRecordSink {
		let sink = sink ?? LoggerRecordSink(now: { [today] in today })
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: retention))
		return sink
	}
	private func append(_ sink: LoggerRecordSink, _ line: String = "line", variant: String = "info", topics: [String] = [],
						day: String? = nil, id: String = "s:1") -> Bool {
		sink.append(line: line, variant: variant, topics: topics, calendarDate: day ?? self.day, operationId: id)
	}

	// ==========================================
	// ===== 1.1) Which files are written =======
	// ==========================================

	func testAFileThatIsNotTheLoggersOwnIsNeverWritten() throws {
		let target = path("someone"), today = path(name(day))
		let places: [(String, () throws -> Void)] = [
			("a link", { XCTAssertEqual(symlink(target, today), 0) }),
			("a file with another name", { XCTAssertEqual(link(target, today), 0) }),
			("a pipe", { XCTAssertEqual(mkfifo(today, 0o600), 0) }),
			("a folder", { XCTAssertEqual(mkdir(today, 0o700), 0) }),
		]
		let files = openFileCount()
		for (what, place) in places {
			try Data("mine".utf8).write(to: URL(fileURLWithPath: target))
			try place()
			do {
				let sink = ready()
				XCTAssertFalse(append(sink), what)
				XCTAssertEqual(try String(contentsOfFile: target, encoding: .utf8), "mine", what)
				try FileManager.default.removeItem(atPath: today)
				XCTAssertTrue(append(sink), "\(what): written once it is gone")
				XCTAssertEqual(text(name(day)), "line\n", what)
				XCTAssertTrue(sink.settleOwnedResources())
			}
			XCTAssertEqual(openFileCount(), files, what)
			try FileManager.default.removeItem(atPath: today)
		}
	}

	func testALogIsReadableByItsUserAlone() throws {
		XCTAssertTrue(FileManager.default.createFile(atPath: path(name(day)), contents: Data("before\n".utf8), attributes: [.posixPermissions: 0o644]))
		XCTAssertTrue(append(ready(), variant: "warn"))
		XCTAssertEqual(text(name(day)), "before\nline\n")
		for file in [name(day), name(day, errors: true)] {
			var value = stat()
			XCTAssertEqual(lstat(path(file), &value), 0)
			XCTAssertEqual(value.st_mode & 0o7777, 0o600, file)
		}
	}

	func testAFileReplacedBetweenTwoLinesIsNotWrittenThroughTheFormerOne() throws {
		let sink = ready(), file = path(name(day))
		XCTAssertTrue(append(sink, "first"))
		XCTAssertEqual(rename(file, file + "-moved"), 0)
		XCTAssertTrue(append(sink, "second", id: "s:2"))
		XCTAssertEqual(text(name(day)), "second\n")
		XCTAssertEqual(try String(contentsOfFile: file + "-moved", encoding: .utf8), "first\n")
		// Another file at the same name, which is not a log.
		XCTAssertEqual(unlink(file), 0)
		XCTAssertEqual(symlink(file + "-moved", file), 0)
		XCTAssertFalse(append(sink, "third", id: "s:3"))
		XCTAssertEqual(try String(contentsOfFile: file + "-moved", encoding: .utf8), "first\n")
	}

	func testErrorsAndWarningsAreAlsoInTheErrorsFile() throws {
		let sink = ready()
		for (index, variant) in ["debug", "trace", "done", "info", "start", "success", "warn", "error"].enumerated() {
			XCTAssertTrue(append(sink, variant, variant: variant, id: "s:\(index)"), variant)
		}
		XCTAssertEqual(text(name(day)), "debug\ntrace\ndone\ninfo\nstart\nsuccess\nwarn\nerror\n")
		XCTAssertEqual(text(name(day, errors: true)), "warn\nerror\n")
		XCTAssertFalse(append(sink, variant: "warning", id: "s:9"))
		XCTAssertFalse(append(sink, variant: "", id: "s:9"))
		XCTAssertFalse(append(sink, topics: ["llm"], id: "s:9"))
		XCTAssertFalse(append(sink, id: ""))
	}

	func testALineIsWholeAndBounded() {
		let sink = ready()
		XCTAssertFalse(append(sink, ""))
		XCTAssertTrue(append(sink, "a\0b"))
		XCTAssertEqual(text(name(day)), "a\\0b\n")
		XCTAssertFalse(append(sink, String(repeating: "é", count: 24 * 1024) + "x", id: "s:2"))
		XCTAssertTrue(append(sink, String(repeating: "é", count: 24 * 1024), id: "s:2"))
		for date in ["2026-8-14", "2026-02-30", "2026-13-01", "26-08-14", "2026/08/14", "2026-08-14x", "", "../../../x", "2026-08-1٤"] {
			XCTAssertFalse(append(sink, day: date, id: "s:3"), date)
		}
	}

	// =============================================
	// ===== 1.2) A line that cannot be written ====
	// =============================================

	func testALineHeldBackIsWrittenOnceTheFileIsFree() throws {
		let sink = ready(), other = Darwin.open(path(name(day)), O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
		defer { Darwin.close(other) }
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX), 0)
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertFalse(append(sink))
		let elapsed = ProcessInfo.processInfo.systemUptime - started
		XCTAssertGreaterThan(elapsed, 0.2, "another writer gets a moment to finish")
		XCTAssertLessThan(elapsed, 5)
		XCTAssertGreaterThan(sink.statistics.lockWaitSeconds, 0.2)
		// It stays the next line: another one, whatever differs, waits for it.
		XCTAssertEqual(ergoptiFlock(other, LOCK_UN), 0)
		XCTAssertFalse(append(sink, id: "s:2"))
		XCTAssertFalse(append(sink, "other"))
		XCTAssertFalse(append(sink, variant: "debug"))
		XCTAssertFalse(append(sink, day: "2026-08-15"))
		XCTAssertEqual(text(name(day)), "")
		XCTAssertTrue(append(sink))
		XCTAssertEqual(text(name(day)), "line\n")
		// The file is free again for the other writer.
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX | LOCK_NB), 0)
	}

	func testALineHeldBackIsWrittenBeforeTheFolderChanges() throws {
		let sink = ready(), second = folder.appendingPathComponent("second")
		let other = Darwin.open(path(name(day)), O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
		defer { Darwin.close(other) }
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX), 0)
		XCTAssertFalse(append(sink))
		XCTAssertFalse(sink.configure(directoryPath: second.path, retentionDays: 14), "the line is still owed")
		XCTAssertEqual(ergoptiFlock(other, LOCK_UN), 0)
		XCTAssertTrue(sink.configure(directoryPath: second.path, retentionDays: 14))
		XCTAssertEqual(text(name(day)), "line\n")
		XCTAssertTrue(append(sink, "later", id: "s:2"))
		XCTAssertEqual(try String(contentsOfFile: second.appendingPathComponent(name(day)).path, encoding: .utf8), "later\n")
		XCTAssertEqual(text(name(day)), "line\n")
	}

	// ==========================================
	// ===== 1.3) What is opened and closed =====
	// ==========================================

	func testEveryFileIsClosedAtTheEndAndAtMidnight() {
		let files = openFileCount()
		do {
			let sink = ready()
			XCTAssertEqual(openFileCount(), files + 1, "the folder")
			XCTAssertTrue(append(sink, variant: "error"))
			XCTAssertTrue(append(sink, id: "s:2"))
			XCTAssertEqual(openFileCount(), files + 3, "two logs kept open")
			XCTAssertEqual(sink.statistics, LoggerSinkStatistics(appends: 2, opens: 2, lockWaitSeconds: sink.statistics.lockWaitSeconds,
																 writeSeconds: sink.statistics.writeSeconds))
			XCTAssertTrue(append(sink, day: "2026-08-15", id: "s:3"))
			XCTAssertEqual(openFileCount(), files + 2, "yesterday's are closed")
			sink.resetStatistics()
			XCTAssertEqual(sink.statistics, LoggerSinkStatistics())
			_ = ready(sink)
			XCTAssertEqual(openFileCount(), files + 1, "the former folder and its files are closed")
			XCTAssertTrue(append(sink, id: "s:4"))
			XCTAssertTrue(sink.settleOwnedResources())
			XCTAssertEqual(openFileCount(), files)
			XCTAssertTrue(sink.settleOwnedResources(), "twice closes nothing")
			XCTAssertFalse(append(sink, id: "s:5"), "no folder any more")
			_ = ready(sink)
			XCTAssertTrue(append(sink, id: "s:6"))
		}
		XCTAssertEqual(openFileCount(), files, "a sink let go closes its files")
	}

	func testAFileTheSystemRefusesToCloseStopsTheLogger() {
		var refused = 0
		let sink = ready(LoggerRecordSink(now: { [today] in today }, closeOperation: { refused += 1; Darwin.close($0); errno = EIO; return -1 }))
		XCTAssertTrue(append(sink))
		XCTAssertEqual(sink.ownedCloseError, 0)
		XCTAssertFalse(append(sink, day: "2026-08-15", id: "s:2"), "yesterday's log did not close")
		XCTAssertEqual(sink.ownedCloseError, EIO)
		XCTAssertFalse(append(sink, day: "2026-08-15", id: "s:2"))
		XCTAssertFalse(sink.configure(directoryPath: folder.path, retentionDays: 14))
		XCTAssertEqual(sink.lastDirectoryFailure?.refusal, .invalidPath)
		XCTAssertFalse(sink.settleOwnedResources())
		XCTAssertEqual(refused, 2, "the log and the folder, once each")
	}

	func testTheFolderAndItsRetentionAreChecked() {
		let sink = LoggerRecordSink()
		for (days, accepted) in [(0, false), (1, true), (3650, true), (3651, false), (-1, false)] {
			XCTAssertEqual(sink.configure(directoryPath: folder.path, retentionDays: days), accepted, "\(days)")
			XCTAssertEqual(sink.lastDirectoryFailure == nil, accepted)
		}
		XCTAssertFalse(sink.configure(directoryPath: "logs", retentionDays: 14))
		XCTAssertEqual(sink.lastDirectoryFailure, LogDirectoryFailure(path: "logs", refusal: .invalidPath))
		XCTAssertFalse(append(LoggerRecordSink()), "never configured")
	}

	// ===================================
	// ===== 1.4) What is deleted ========
	// ===================================

	func testOnlyTheLoggersOldFilesAreDeleted() throws {
		let retired = try XCTUnwrap(kRetiredTopicalLogNames.sorted().first), former = try XCTUnwrap(kRetiredLogPrefixes.first)
		let deleted = [name("2026-08-11"), name("2020-01-01"), name("2026-08-11", errors: true), retired, former + "2026-08-14" + kLogFileExtension]
		let kept = [name("2026-08-12"), name("2026-08-12", errors: true), name(day), name("2026-02-30"), name("2020-1-1"), name("2020-01-01") + ".gz",
					"x" + name("2020-01-01"), "other_2020-01-01" + kLogFileExtension, former + "notes" + kLogFileExtension, kLogUnifiedPrefix + "2020-01-01.txt"]
		for file in deleted + kept { try Data(file.utf8).write(to: folder.appendingPathComponent(file)) }
		// Old names that are not the logger's own files.
		try FileManager.default.createDirectory(atPath: path(name("2020-01-02")), withIntermediateDirectories: false)
		XCTAssertEqual(symlink(path(name(day)), path(name("2020-01-03"))), 0)
		XCTAssertEqual(link(path(name("2026-08-12")), path(name("2020-01-04"))), 0)
		let foreign = [name("2020-01-02"), name("2020-01-03"), name("2020-01-04")]
		let files = openFileCount()
		let sink = ready(retention: 2)
		XCTAssertEqual(try contents(), (deleted + kept + foreign).sorted(), "nothing before the answer is sent")
		XCTAssertTrue(sink.performDeferredMaintenance())
		XCTAssertEqual(try contents(), (kept + foreign).sorted())
		XCTAssertFalse(sink.performDeferredMaintenance(), "once a day")
		XCTAssertTrue(append(sink))
		XCTAssertFalse(sink.performDeferredMaintenance())
		XCTAssertTrue(sink.settleOwnedResources())
		XCTAssertEqual(openFileCount(), files)
	}

	func testALogIsKeptAWholeDayWhateverTheHour() {
		for hour in [0, 23] {
			func expired(_ day: String) -> Bool { LoggerRecordSink.datedLogExpired(fileDay: day, now: date("2026-03-02", hour: hour), retentionDays: 2) }
			XCTAssertFalse(expired("2026-02-28"))
			XCTAssertTrue(expired("2026-02-27"))
			XCTAssertFalse(expired("2026-03-03"))
		}
	}

	func testAFormerNameIsRecognisedWithItsDateOnly() throws {
		let prefix = try XCTUnwrap(kRetiredLogPrefixes.first)
		for (date, recognised) in [("2020-01-31", true), ("2020-1-031", false), ("20200-1-31", false), ("2020-01-3x", false), ("2020-01-310", false),
								   ("2020_01_31", false), ("2020-01-3٤", false), ("----------", false), ("", false)] {
			XCTAssertEqual(LoggerRecordSink.isRetiredDatedLog(prefix + date + kLogFileExtension), recognised, date)
		}
		XCTAssertFalse(LoggerRecordSink.isRetiredDatedLog("x" + prefix + "2020-01-31" + kLogFileExtension))
		XCTAssertFalse(LoggerRecordSink.isRetiredDatedLog(prefix + "2020-01-31.txt"))
	}

	// =========================================
	// ===== 1.5) The local model's lines ======
	// =========================================

	func testTheModelsLinesGoToTheDayTheyAreWritten() throws {
		var now = date(day, hour: 9)
		let sink = LoggerRecordSink(now: { now })
		XCTAssertFalse(sink.appendDaemon(line: "early", operationId: "d:0"), "no folder yet")
		XCTAssertTrue(sink.configureDaemon(directoryPath: folder.path))
		XCTAssertTrue(sink.appendDaemon(line: "ready", operationId: "d:1"))
		XCTAssertEqual(text(name(day)), "09:00:00 [OLLAMA-SERVER] ready\n")
		now = date("2026-08-15", hour: 23)
		XCTAssertTrue(sink.appendDaemon(line: "later", operationId: "d:2"))
		XCTAssertEqual(text(name("2026-08-15")), "23:00:00 [OLLAMA-SERVER] later\n")
		// The folder was moved away: nothing follows it.
		let moved = folder.path + " moved"
		XCTAssertEqual(rename(folder.path, moved), 0)
		XCTAssertFalse(sink.appendDaemon(line: "lost", operationId: "d:3"))
		try FileManager.default.createDirectory(atPath: folder.path, withIntermediateDirectories: false)
		XCTAssertFalse(sink.appendDaemon(line: "lost", operationId: "d:3"), "another folder at its name")
		try FileManager.default.removeItem(atPath: folder.path)
		XCTAssertEqual(rename(moved, folder.path), 0)
		XCTAssertTrue(sink.appendDaemon(line: "back", operationId: "d:3"))
	}
}
