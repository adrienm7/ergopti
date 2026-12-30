// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaSystemAnswerTests.swift

// ==============================================================================
// MODULE: Managed Ollama System Answer Tests
// DESCRIPTION:
// The role that talks to the local AI when time passes at a chosen moment, when a
// signal stops it, or when the system answers a connection, a write or a close badly.
// ==============================================================================

#if os(Linux)
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaSystemAnswerTests: XCTestCase {
	private typealias Role = ManagedOllamaAPIWorker
	private typealias Heard = (status: Int32, reason: String?, last: [String: Any])
	private var opened: [Int32] = [], formerSignals: [(Int32, sigaction)] = []
	private var server: InstalledOllamaServer?

	override func setUp() {
		for number in [SIGTERM, SIGINT, SIGHUP, SIGPIPE] {
			var former = sigaction()
			XCTAssertEqual(sigaction(number, nil, &former), 0)
			formerSignals.append((number, former))
		}
	}
	override func tearDownWithError() throws {
		for descriptor in opened { Darwin.close(descriptor) }
		for (number, former) in formerSignals { var former = former; sigaction(number, &former, nil) }
		try server?.leave()
	}

	private func makePipe() -> (read: Int32, write: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		opened += ends
		return (ends[0], ends[1])
	}
	private func line(_ fields: [String: Any]) throws -> String { String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self) + "\n" }
	/// Runs the role in this process, its input held by the pipe whose writing end `prepare` learns.
	private func run(_ arguments: [String], _ text: String = "", _ prepare: (SystemAnswer, Int32) -> Void = { _, _ in }) throws -> Heard {
		let feed = makePipe(), answer = makePipe()
		fflush(nil)
		let input = fcntl(STDIN_FILENO, F_DUPFD_CLOEXEC, 10), output = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 10)
		dup2(feed.read, STDIN_FILENO); dup2(answer.write, STDOUT_FILENO)
		_ = text.withCString { Darwin.write(feed.write, $0, strlen($0)) }
		let status = SystemAnswer.during({ prepare($0, feed.write) }) { _ in Role.run(arguments: ["launcher"] + arguments) }
		dup2(input, STDIN_FILENO); dup2(output, STDOUT_FILENO)
		Darwin.close(input); Darwin.close(output)
		_ = fcntl(answer.read, F_SETFL, O_NONBLOCK)
		var bytes = [UInt8](repeating: 0, count: 65_536), last = Data()
		var said = Data(bytes.prefix(max(0, Darwin.read(answer.read, &bytes, bytes.count))))
		said = Data(bytes.prefix(said.count))
		while said.count >= 5 {
			let length = said.prefix(4).reduce(0) { $0 << 8 | Int($1) }
			last = Data(said.dropFirst(5).prefix(length - 1))
			said = Data(said.dropFirst(4 + length))
		}
		let fields = (try? JSONSerialization.jsonObject(with: last)) as? [String: Any] ?? [:]
		return (status, fields["reason"] as? String, fields)
	}
	private func installed(isAliased: Bool = false) throws -> InstalledOllamaServer {
		let started = try InstalledOllamaServer(isAliased: isAliased)
		server = started
		return started
	}
	/// A request for a port of this computer; `isOpen` when somebody who is not the server listens there.
	private func foreign(isOpen: Bool) throws -> String {
		let descriptor = Darwin.socket(AF_INET, SOCK_STREAM, 0)
		_ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
		if isOpen { opened.append(descriptor) }
		var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = in_addr_t(INADDR_LOOPBACK).bigEndian
		withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
			XCTAssertEqual(Darwin.bind(descriptor, $0, size), 0)
			XCTAssertEqual(Darwin.getsockname(descriptor, $0, &size), 0)
		} }
		if isOpen { XCTAssertEqual(listen(descriptor, 4), 0) } else { Darwin.close(descriptor) }
		let home = URL(fileURLWithPath: String(cString: getenv("HOME")))
		return try line(["version": 1, "executable": home.appendingPathComponent(kMacOSSupportHomeRelativePath + "/ollama-native-http/ollama").standardizedFileURL.path,
			"device": "1", "inode": "2", "port": Int(UInt16(bigEndian: address.sin_port)), "timeout_ms": 1000])
	}

	// ===========================
	// ===== 1.1) Its time =====
	// ===========================

	/// The last thousandth of the last half counts, and it is told as one whole.
	func testTheLastHalfThousandthIsStillTime() throws {
		let start = ProcessInfo.processInfo.systemUptime
		let link = ManagedOllamaConnection(-1, deadline: nil, idleMilliseconds: 1000, lastProgress: start, parent: getppid(), cancellation: ManagedOllamaCancellation())
		try SystemAnswer.during({ $0.pass { _ in start + 0.9995 } }) { _ in XCTAssertEqual(try link.remaining(), 1) }
		try SystemAnswer.during({ $0.pass { _ in start + 1.0001 } }) { _ in XCTAssertThrowsError(try link.remaining()) }
	}

	/// A request that ends within its last thousandth is in time, for the silence, for the whole and for the connection.
	func testARequestInItsLastThousandthIsInTime() throws {
		let text = try foreign(isOpen: false), start = ProcessInfo.processInfo.systemUptime
		var now = start, looks = 0
		let heard = try run([Role.probeFlag, "1000"]) { answers, input in
			answers.pass { _ in now }
			answers.give(.poll, when: { $0.events.first?.fd == STDIN_FILENO }, .before { _ in
				looks += 1
				if looks == 1 { now = start + 0.9995 }
				if looks == 2 { _ = text.withCString { Darwin.write(input, $0, strlen($0)) } }
			})
		}
		XCTAssertEqual(heard.status, 74)
		XCTAssertEqual(heard.reason, "connect")
	}

	/// The state of a stop is shared by two threads: each look and each change takes its lock.
	func testAStopIsReadAndSetUnderItsLock() {
		let stop = ManagedOllamaCancellation()
		XCTAssertEqual(SystemAnswer.locks { stop.set() }, 1)
		XCTAssertEqual(SystemAnswer.locks { XCTAssertTrue(stop.cancelled) }, 1)
	}

	// ============================
	// ===== 1.2) Its input =====
	// ============================

	/// It waits for its input alone, goes on after an interruption, and an end is an end at the first read.
	func testItsInputIsReadByteByByteUntilItsEnd() throws {
		for (name, answer) in [("the end", SystemAnswer.Answer.value(0)), ("a refusal", .error(EIO))] {
			var reads = 0
			let heard = try run([Role.probeFlag, "1000"], "{}") { answers, _ in
				answers.give(.read, when: { $0.number == STDIN_FILENO }, .before { _ in reads += 1 })
				answers.give(.read, at: 2...Int.max, when: { $0.number == STDIN_FILENO }, answer)
				answers.give(.poll, .after { asked, _ in XCTAssertEqual(asked.events.count, 1) })
			}
			XCTAssertEqual(heard.status, 64, name)
			XCTAssertEqual(reads, 2, name)
		}
		let heard = try run([Role.probeFlag, "1000"], try foreign(isOpen: false)) { answers, _ in
			answers.give(.read, at: 2...2, when: { $0.number == STDIN_FILENO }, .error(EINTR))
		}
		XCTAssertEqual(heard.reason, "connect", "the request was read whole")
	}

	// =================================
	// ===== 1.3) Its connection =====
	// =================================

	func testAnInterruptedWriteOrReadGoesOn() throws {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends), 0)
		opened += ends
		let link = ManagedOllamaConnection(ends[0], deadline: nil, idleMilliseconds: 5000, lastProgress: ProcessInfo.processInfo.systemUptime,
			parent: getppid(), cancellation: ManagedOllamaCancellation())
		for error in [EINTR, EAGAIN] {
			try SystemAnswer.during({ $0.give(.write, at: 1...1, .error(error)) }) { _ in try link.send(Data("ab".utf8)) }
			var bytes = [UInt8](repeating: 0, count: 8)
			XCTAssertEqual(Darwin.read(ends[1], &bytes, bytes.count), 2)
			XCTAssertEqual(Darwin.write(ends[1], &bytes, 2), 2)
			try SystemAnswer.during({ $0.give(.read, at: 1...1, .error(error)) }) { _ in XCTAssertEqual(try link.receive(), Data("ab".utf8)) }
		}
	}

	/// It asks this computer alone; an answer at once is a connection, a refusal at once is not.
	func testItConnectsToThisComputerAlone() throws {
		let text = try foreign(isOpen: true)
		var asked: sockaddr_in?
		let refused = try run([Role.probeFlag, "1000"], text) { answers, _ in
			answers.give(.connect, .before { asked = $0.address })
			answers.give(.connect, .error(EACCES))
		}
		XCTAssertEqual(asked?.sin_addr.s_addr, in_addr_t(INADDR_LOOPBACK).bigEndian)
		XCTAssertEqual(refused.reason, "connect")
		// Said to be connected, it goes on to look for its server, and finds none behind this socket.
		let connected = try run([Role.probeFlag, "1000"], text) { answers, _ in answers.give(.connect, .before { _ in errno = EACCES }); answers.give(.connect, .value(0)) }
		XCTAssertNotNil(connected.reason)
		XCTAssertNotEqual(connected.reason, "connect")
	}

	/// Between two looks for its server it waits for nothing but the time.
	func testItWaitsForTimeAloneBetweenTwoLooks() throws {
		var waits: [[Int32]] = []
		let heard = try run([Role.probeFlag, "1000"], try foreign(isOpen: true)) { answers, _ in
			answers.give(.poll, when: { $0.events.first?.events == 0 }, .before { waits.append($0.events.map(\.fd)) })
		}
		XCTAssertEqual(heard.reason, "deadline")
		XCTAssertGreaterThan(waits.count, 3)
		XCTAssertTrue(waits.allSatisfy { $0 == [-1] }, "\(waits.prefix(3))")
	}

	// ============================
	// ===== 1.4) Its server =====
	// ============================

	/// Its time may end in the middle of the look for its server, or just after it found it.
	func testTheTimeCountsUntilTheServerIsKnown() throws {
		let probe = try line(installed().probe)
		var isLate = false
		let during = try run([Role.probeFlag, "5000"], probe) { answers, _ in
			answers.pass { isLate ? $0 + 1000 : $0 }
			answers.give(.getsockname, .before { _ in isLate = true })
		}
		XCTAssertEqual(during.reason, "deadline")
		XCTAssertEqual(during.status, 124)
		var isLooked = false
		let after = try run([Role.probeFlag, "5000"], probe) { answers, _ in
			answers.give(.getsockname, .before { _ in isLooked = true })
			answers.give(.clock, when: { $0.size == 1 && isLooked }, .seconds { $0 + 1000 })
			answers.pass { $0 }
		}
		XCTAssertEqual(after.reason, "deadline")
		XCTAssertNotNil(after.last["listener"] as? [String: Any], "the server was found")
	}

	/// The connection must be closed before anything is said of a success; a close that failed ends it without a word.
	func testAConnectionThatDoesNotCloseIsAFailureWithoutAWord() throws {
		let probe = try line(installed().probe)
		for text in [probe, try foreign(isOpen: false)] {
			let heard = try run([Role.probeFlag, "5000"].map { $0 == "5000" && text != probe ? "1000" : $0 }, text) { answers, _ in
				answers.give(.close, when: { $0.place.hasPrefix("socket:") }, .doneButRefused(EIO))
			}
			XCTAssertEqual(heard.status, 74)
			XCTAssertNil(heard.reason)
		}
	}

	/// A frame that could not be written is told as such when the last word can be.
	func testAnAnswerThatCouldNotBePassedOnIsUnavailable() throws {
		let server = try installed(), found = try run([Role.probeFlag, "5000"], line(server.probe))
		let request = server.request(to: try XCTUnwrap(found.last["listener"] as? [String: Any]))
		let heard = try run([Role.requestFlag, "5000", "5000"], line(request)) { answers, _ in
			answers.give(.write, at: 1...1, when: { $0.number == STDOUT_FILENO }, .error(EPIPE))
		}
		XCTAssertEqual(heard.reason, "unavailable")
		XCTAssertEqual(heard.status, 74)
	}

	/// The second name of its server is let go in every case, and a file of it that does not close is no success.
	func testTheSecondNameOfItsServerIsLetGo() throws {
		let server = try installed(isAliased: true), probe = try line(server.probe)
		let found = try run([Role.probeFlag, "5000"], probe)
		XCTAssertEqual(found.reason, "complete")
		var foreign = server.request(to: try XCTUnwrap(found.last["listener"] as? [String: Any]))
		foreign["start_microseconds"] = "1"
		let text = try line(foreign)
		XCTAssertEqual(try run([Role.requestFlag, "5000", "5000"], text).reason, "admission")
		// Each run leaves the same pipes to the end of this test.
		let before = steadyOpenFileCount()
		XCTAssertEqual(try run([Role.requestFlag, "5000", "5000"], text).reason, "admission")
		assertOpenFiles(comeBackTo: before + 4, "the second name")
		let unclosed = try run([Role.probeFlag, "5000"], probe) { answers, _ in
			answers.give(.close, when: { $0.place.hasSuffix("/source.json") }, .doneButRefused(EIO))
		}
		XCTAssertEqual(unclosed.reason, "protocol")
		XCTAssertEqual(unclosed.status, 74)
	}
}
#endif
