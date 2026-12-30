// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LoggerSystemAnswerTests.swift

// ==============================================================================
// MODULE: Logger System Answer Tests
// DESCRIPTION:
// The log writer when a file belongs to somebody else or lies on another disk, when
// a look, a lock or a socket is refused, and when a record takes far too long.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LoggerSystemAnswerTests: XCTestCase {
	private typealias Change = (inout stat) -> Void
	private var folder: URL!
	private let day = "2026-12-30"
	private var today: String { path(kLogUnifiedPrefix + day + kLogFileExtension) }
	private var expired: String { path(kLogUnifiedPrefix + "2001-01-01" + kLogFileExtension) }

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func path(_ name: String) -> String { folder.appendingPathComponent(name).path }
	private func say(_ sink: LoggerRecordSink, _ word: String = "word") -> Bool {
		sink.append(line: word, variant: "info", topics: [], calendarDate: day, operationId: word)
	}
	private func written() -> String? { try? String(contentsOfFile: today, encoding: .utf8) }
	private func sink() -> LoggerRecordSink {
		let sink = LoggerRecordSink()
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		return sink
	}

	// ==============================
	// ===== 1.1) Its folder =====
	// ==============================

	/// A folder that was opened, then cannot be looked at, is told with the system's reason and closed.
	func testAFolderNobodyCanLookAtIsRefusedWithItsReason() {
		var looks = 0
		let isFolder: (SystemSubject) -> Bool = { $0.place == self.folder.path }
		SystemAnswer.during({ $0.give(.fstat, when: isFolder, .before { _ in looks += 1 }) }) { _ in _ = sink() }
		XCTAssertEqual(looks, 2, "once by who finds it, once by who keeps it")
		let last = looks, files = steadyOpenFileCount(), refused = LoggerRecordSink()
		SystemAnswer.during({ $0.give(.fstat, at: last...last, when: isFolder, .error(EIO)) }) { _ in
			XCTAssertFalse(refused.configure(directoryPath: folder.path, retentionDays: 7))
		}
		XCTAssertEqual(refused.lastDirectoryFailure, LogDirectoryFailure(path: folder.path, refusal: .unavailable(errorCode: EIO)))
		assertOpenFiles(comeBackTo: files, "the folder")
	}

	/// What the local program says goes only to the folder that is held, still there and this account's.
	func testALineOfTheLocalProgramNeedsItsFolder() {
		let sink = sink(), isFolder: (SystemSubject) -> Bool = { $0.place == self.folder.path }
		XCTAssertTrue(sink.appendDaemon(line: "first", operationId: "1"))
		let changes: [(String, Change)] = [("owner", { $0.st_uid += 1 }), ("disk", { $0.st_dev += 1 }), ("folder", { $0.st_ino += 1 })]
		for (name, change) in changes {
			SystemAnswer.during({ $0.give(.fstat, when: isFolder, .status(change)) }) { _ in
				XCTAssertFalse(sink.appendDaemon(line: "second", operationId: "2"), name)
			}
		}
		XCTAssertTrue(sink.appendDaemon(line: "second", operationId: "2"))
	}

	// =============================
	// ===== 1.2) Its file =====
	// =============================

	/// A log that is kept open is written only while its name leads to it, disk included.
	func testALogOnAnotherDiskIsOpenedAgain() {
		let sink = sink()
		XCTAssertTrue(say(sink, "first"))
		SystemAnswer.during({ $0.give(.fstatat, .status { $0.st_dev += 1 }) }) { _ in
			let opened = sink.statistics.opens
			XCTAssertTrue(say(sink, "second"))
			XCTAssertEqual(sink.statistics.opens, opened + 1)
		}
	}

	/// The file is looked at when it is opened, once locked, and for its size: each look counts.
	func testALogOfSomebodyElseIsNotWritten() throws {
		let isLog: (SystemSubject) -> Bool = { $0.place == self.today }
		let looks: [(String, ClosedRange<Int>, SystemAnswer.Answer)] = [
			("owner when opened", 1...1, .status { $0.st_uid += 1 }), ("owner when locked", 2...2, .status { $0.st_uid += 1 }),
			("disk when locked", 2...2, .status { $0.st_dev += 1 }), ("file when locked", 2...2, .status { $0.st_ino += 1 }),
			("no size", 3...3, .error(EIO)),
		]
		for (name, turns, answer) in looks {
			let sink = sink()
			SystemAnswer.during({ $0.give(.fstat, at: turns, when: isLog, answer) }) { _ in XCTAssertFalse(say(sink), name) }
			XCTAssertEqual(written(), "", name)
		}
	}

	/// The day of a line is the one of this computer, not of a zone that the program chose for itself.
	func testTheDayIsTheOneOfThisComputer() throws {
		let former = NSTimeZone.default
		defer { NSTimeZone.default = former }
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = .current
		let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 10, day: 10, hour: 12)))
		for hours in [-14, 14] {
			NSTimeZone.default = try XCTUnwrap(TimeZone(secondsFromGMT: hours * 3600))
			let sink = LoggerRecordSink(now: { noon })
			XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
			XCTAssertTrue(sink.appendDaemon(line: "word", operationId: "\(hours)"))
		}
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [kLogUnifiedPrefix + "2026-10-10" + kLogFileExtension])
	}

	func testAnInterruptedLockIsAskedAgain() {
		let sink = sink()
		SystemAnswer.during({ $0.give(.flock, at: 1...1, .error(EINTR)) }) { _ in XCTAssertTrue(say(sink)) }
	}

	// ====================================
	// ===== 1.3) A record cut short =====
	// ====================================

	/// A sink that wrote one byte of a record and could not take it back.
	private func indebted(_ held: @escaping (Int32) -> Void = { _ in }, isRepaired: @escaping () -> Bool) -> LoggerRecordSink {
		var writes = 0
		let sink = LoggerRecordSink(writeOperation: { descriptor, bytes, count in
			writes += 1
			guard writes < 3 else { return Darwin.write(descriptor, bytes, count) }
			guard writes == 1 else { errno = ENOSPC; return -1 }
			held(descriptor)
			return Darwin.write(descriptor, bytes, 1)
		}, truncateOperation: { descriptor, size in
			guard isRepaired() else { errno = EIO; return -1 }
			return Darwin.ftruncate(descriptor, size)
		})
		XCTAssertTrue(sink.configure(directoryPath: folder.path, retentionDays: 7))
		XCTAssertFalse(say(sink))
		return sink
	}

	/// The lock is given back before the file is closed: a copy of it elsewhere would keep it.
	func testALogLetGoIsUnlockedThoughACopyOfItIsOpen() {
		var copy: Int32 = -1
		do { _ = indebted({ copy = fcntl($0, F_DUPFD_CLOEXEC, 10) }, isRepaired: { false }) }
		XCTAssertGreaterThanOrEqual(copy, 0)
		defer { Darwin.close(copy) }
		let other = Darwin.open(today, O_RDONLY | O_CLOEXEC)
		defer { Darwin.close(other) }
		XCTAssertEqual(ergoptiFlock(other, LOCK_EX | LOCK_NB), 0)
	}

	/// A repaired log that stays locked takes no record: nobody else could write there.
	func testALogThatStaysLockedTakesNoRecord() {
		var isRepaired = false
		let sink = indebted(isRepaired: { isRepaired })
		isRepaired = true
		SystemAnswer.during({ $0.give(.flock, at: 1...1, when: { $0.size == Int(LOCK_UN) }, .error(EIO)) }) { answers in
			XCTAssertFalse(say(sink))
			XCTAssertEqual(answers.count(.flock), 1, "no other lock is asked for")
		}
		XCTAssertEqual(written(), "")
		XCTAssertTrue(say(sink))
		XCTAssertEqual(written(), "word\n")
	}

	// ==============================
	// ===== 1.4) Old logs =====
	// ==============================

	/// An old log is removed only when it is this account's.
	func testAnOldLogOfSomebodyElseStays() {
		XCTAssertTrue(FileManager.default.createFile(atPath: expired, contents: Data()))
		SystemAnswer.during({ $0.give(.fstatat, .status { $0.st_uid += 1 }) }) { _ in XCTAssertTrue(sink().performDeferredMaintenance()) }
		XCTAssertTrue(FileManager.default.fileExists(atPath: expired))
		XCTAssertTrue(sink().performDeferredMaintenance())
		XCTAssertFalse(FileManager.default.fileExists(atPath: expired))
	}

	/// A folder that opens and cannot be listed is closed, the first descriptor included; one that does not open has nothing to close.
	func testAFolderThatCannotBeListedIsClosed() {
		for isFirst in [false, true] {
			let sink = sink(), files = steadyOpenFileCount(), saved = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10)
			if isFirst { Darwin.close(STDIN_FILENO) }
			SystemAnswer.during({ $0.give(.fdopendir, .error(ENOMEM)) }) { _ in XCTAssertTrue(sink.performDeferredMaintenance()) }
			XCTAssertEqual(fcntl(STDIN_FILENO, F_GETFD) < 0, isFirst)
			dup2(saved, STDIN_FILENO)
			Darwin.close(saved)
			assertOpenFiles(comeBackTo: files, "first: \(isFirst)")
		}
		let sink = sink()
		var closed: [Int32] = []
		SystemAnswer.during({ answers in
			answers.give(.openat, .error(EMFILE))
			answers.give(.close, .before { closed.append($0.number) })
		}) { _ in XCTAssertTrue(sink.performDeferredMaintenance()) }
		XCTAssertEqual(closed, [])
	}

	// ==============================
	// ===== 1.5) Its socket =====
	// ==============================

	/// A socket the system refuses at any step is no logger, and stays open for nobody.
	func testARefusedSocketIsClosedAndSaid() {
		LoggerDatagramWorker(slowOperationReporter: { _ in })?.stop()
		let files = steadyOpenFileCount()
		let steps: [(String, (SystemAnswer) -> Void)] = [
			("not inherited", { $0.give(.control, when: { $0.size == Int(F_SETFD) }, .error(EBADF)) }),
			("no waiting", { $0.give(.control, when: { $0.size == Int(F_SETFL) }, .error(EBADF)) }),
			("place", { $0.give(.bind, .error(EADDRINUSE)) }), ("name", { $0.give(.getsockname, .error(ENOBUFS)) }),
		]
		for (name, refuse) in steps {
			SystemAnswer.during(refuse) { _ in XCTAssertNil(LoggerDatagramWorker(slowOperationReporter: { _ in }), name) }
			assertOpenFiles(comeBackTo: files, name)
		}
		SystemAnswer.during({ $0.give(.socket, .error(EMFILE)) }) { answers in
			XCTAssertNil(LoggerDatagramWorker(slowOperationReporter: { _ in }))
			XCTAssertEqual(answers.count(.control), 0, "nothing is asked about a socket that is not")
			XCTAssertEqual(answers.count(.close), 0)
		}
	}

	private func client() -> Int32 {
		let number = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
		addTeardownBlock { Darwin.close(number) }
		var limit = timeval(tv_sec: 5, tv_usec: 0)
		XCTAssertEqual(setsockopt(number, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size)), 0)
		return number
	}
	private func send(_ fields: [String: Any], from client: Int32, to worker: LoggerDatagramWorker) throws {
		try send(try JSONSerialization.data(withJSONObject: fields), from: client, to: worker)
	}
	private func send(_ packet: Data, from client: Int32, to worker: LoggerDatagramWorker) throws {
		var address = sockaddr_in()
		address.sin_family = sa_family_t(AF_INET)
		address.sin_port = worker.endpoint.port.bigEndian
		address.sin_addr = in_addr(s_addr: in_addr_t(INADDR_LOOPBACK).bigEndian)
		let sent = packet.withUnsafeBytes { bytes in
			withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				Darwin.sendto(client, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
			} }
		}
		XCTAssertEqual(sent, packet.count)
	}
	private func isAnswered(_ client: Int32) -> Bool {
		var answer = [UInt8](repeating: 0, count: 4096)
		return Darwin.recv(client, &answer, answer.count, 0) > 0
	}
	private func configure(_ worker: LoggerDatagramWorker, token: String? = nil) -> [String: Any] {
		["v": 1, "token": token ?? worker.endpoint.token, "kind": "configure", "session": "one", "sequence": 0, "log_dir": folder.path, "retention_days": 14]
	}

	/// Once nothing is left to read, it sleeps until the next datagram.
	func testAnEmptySocketIsNotReadAgainAndAgain() throws {
		let worker = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { _ in })), client = client()
		defer { worker.stop() }
		try SystemAnswer.during({ $0.watchEveryThread(for: .receive) }) { answers in
			try send(configure(worker), from: client, to: worker)
			XCTAssertTrue(isAnswered(client))
			// Takes its turn on the worker's queue, after the reading.
			worker.setConfigureRefusalHandler { _ in }
			XCTAssertLessThan(answers.count(.receive), 10)
		}
	}

	/// The bootstrap waits for an answer that left, not for one the system refused to send.
	func testAnAnswerThatDidNotLeaveIsNoReadiness() throws {
		let worker = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { _ in })), client = client()
		defer { worker.stop() }
		var said = 0
		worker.setBootstrapReadyHandler { said += 1 }
		try SystemAnswer.during({ answers in
			answers.watchEveryThread(for: .send)
			answers.give(.send, when: { $0.number != client }, .error(ENOBUFS))
		}) { answers in
			try send(configure(worker), from: client, to: worker)
			let limit = Date(timeIntervalSinceNow: 5)
			while answers.count(.send) < 2 && Date() < limit { usleep(LauncherTimings.testFastPoll.microseconds) }
			XCTAssertEqual(answers.count(.send), 2)
			worker.setConfigureRefusalHandler { _ in }
		}
		XCTAssertEqual(said, 0)
		try send(configure(worker), from: client, to: worker)
		XCTAssertTrue(isAnswered(client))
		worker.setConfigureRefusalHandler { _ in }
		XCTAssertEqual(said, 1)
	}

	/// A datagram that took too long is told, answered or not.
	func testASlowDatagramIsToldEvenWithoutAnAnswer() throws {
		let told = DispatchSemaphore(value: 0), client = client()
		let worker = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { if $0.contains("datagram of") { told.signal() } }))
		defer { worker.stop() }
		var uptime: TimeInterval = 1000
		for token in [worker.endpoint.token, "foreign"] {
			try SystemAnswer.during({ answers in
				answers.watchEveryThread(for: .clock)
				answers.pass { _ in uptime += 1000; return uptime }
			}) { _ in
				try send(configure(worker, token: token), from: client, to: worker)
				XCTAssertEqual(told.wait(timeout: .now() + 5), .success, token == "foreign" ? "without an answer" : "with one")
				worker.setConfigureRefusalHandler { _ in }
			}
		}
	}

	/// An empty datagram is work for nobody: it is neither handled nor timed.
	func testAnEmptyDatagramIsNotHandled() throws {
		let told = ManagedLocked<[String]>([]), client = client()
		let worker = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { word in told.change { $0.append(word) } }))
		defer { worker.stop() }
		var uptime: TimeInterval = 1000
		try SystemAnswer.during({ answers in
			answers.watchEveryThread(for: .clock)
			answers.pass { _ in uptime += 1000; return uptime }
		}) { _ in
			try send(Data(), from: client, to: worker)
			try send(configure(worker), from: client, to: worker)
			XCTAssertTrue(isAnswered(client))
			worker.setConfigureRefusalHandler { _ in }
		}
		XCTAssertTrue(told.value.contains { $0.contains("datagram of") }, "the other one is")
		XCTAssertFalse(told.value.contains { $0.contains("datagram of 0 bytes") }, "\(told.value)")
	}

	func testAPassSaysHowManyReadsItMade() {
		var answers: [LoggerDatagramReadResult] = [.payload(1), .empty, .drained]
		XCTAssertEqual(LoggerDatagramWorker.drainReceiveLoop(receive: { answers.removeFirst() }, consume: { _ in }), 3)
	}

	/// A pass of no read would never empty the socket: it is a mistake of the program, which stops.
	func testAPassOfNoReadStopsTheProgram() {
		XCTAssertTrue(SystemAnswer.stopsTheProgram {
			LoggerDatagramWorker.drainReceiveLoop(maximumReads: 0, receive: { .drained }, consume: { _ in })
		})
	}
}
#endif
