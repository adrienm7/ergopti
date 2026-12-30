// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaConnectionEdgeTests.swift

// ==============================================================================
// MODULE: Managed Ollama Connection Edge Tests
// DESCRIPTION:
// The one connection to the local model server: its time budget, an interrupted
// wait, a stale error number, a socket that refuses a write or a read, and a
// close that must happen once.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaConnectionEdgeTests: XCTestCase {
	private var pair: [Int32] = [-1, -1]
	private var former: (@convention(c) (Int32) -> Void)?

	override func setUp() {
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0)
		former = signal(SIGPIPE, SIG_IGN)
	}
	override func tearDown() {
		for descriptor in pair where descriptor >= 0 { Darwin.close(descriptor) }
		signal(SIGPIPE, former)
	}

	private func link(_ descriptor: Int32? = nil, output: Int32 = STDOUT_FILENO, deadline: TimeInterval? = nil,
							idle: Int = 20_000, lastProgress: TimeInterval = ProcessInfo.processInfo.systemUptime) -> ManagedOllamaConnection {
		ManagedOllamaConnection(descriptor ?? pair[0], output: output, deadline: deadline, idleMilliseconds: idle,
			lastProgress: lastProgress, parent: getppid(), cancellation: .init())
	}

	private func say(_ text: String, on descriptor: Int32) {
		XCTAssertEqual(text.withCString { Darwin.write(descriptor, $0, strlen($0)) }, text.utf8.count)
	}

	private func assertFails(_ expected: ManagedOllamaFailure, line: UInt = #line, _ body: () throws -> Any) {
		XCTAssertThrowsError(try body(), line: line) { XCTAssertEqual($0 as? ManagedOllamaFailure, expected, line: line) }
	}

	func testTheTimeLeftIsTheShorterOfSilenceAndDeadlineInMilliseconds() throws {
		let now = ProcessInfo.processInfo.systemUptime
		let silent = try link(idle: 1_000_000, lastProgress: now - 500).remaining()
		XCTAssertLessThanOrEqual(silent, 500_000)
		XCTAssertGreaterThan(silent, 499_900)
		let bounded = try link(deadline: ProcessInfo.processInfo.systemUptime + 1000, idle: 2_000_000).remaining()
		XCTAssertLessThanOrEqual(bounded, 1_000_000)
		XCTAssertGreaterThan(bounded, 999_900)
	}

	/// A successful call leaves the error number of an earlier one in place.
	func testAStaleErrorNumberNeitherStallsNorRepeatsNorDropsBytes() throws {
		let connection = link(idle: 2000)
		say("x", on: pair[1])
		errno = EINTR
		XCTAssertNoThrow(try connection.ready(pair[0], Int16(POLLIN)))
		errno = EAGAIN
		XCTAssertEqual(try connection.receive(), Data("x".utf8))
		errno = EAGAIN
		try connection.send(Data("y".utf8))
		XCTAssertEqual(shutdown(pair[0], Int32(SHUT_WR)), 0)
		var bytes = [UInt8](repeating: 0, count: 8)
		XCTAssertEqual(Darwin.read(pair[1], &bytes, bytes.count), 1)
		XCTAssertEqual(Darwin.read(pair[1], &bytes, bytes.count), 0, "sent once")
	}

	func testAnInterruptedWaitGoesOn() throws {
		var action = sigaction(), previous = sigaction()
		sigemptyset(&action.sa_mask)
		XCTAssertEqual(sigaction(SIGUSR2, nil, &previous), 0)
		defer { sigaction(SIGUSR2, &previous, nil) }
		// A handler that does nothing, installed without restarting the call.
		signal(SIGUSR2, { _ in })
		XCTAssertEqual(sigaction(SIGUSR2, nil, &action), 0)
		action.sa_flags = 0
		XCTAssertEqual(sigaction(SIGUSR2, &action, nil), 0)
		let connection = link(), waiting = ManagedLocked<pthread_t?>(nil), done = DispatchSemaphore(value: 0)
		let result = ManagedLocked<String>("waiting"), source = pair[0]
		Thread.detachNewThread {
			waiting.change { $0 = pthread_self() }
			do { try connection.ready(source, Int16(POLLIN)); result.change { $0 = "ready" } } catch { result.change { $0 = "\(error)" } }
			done.signal()
		}
		while waiting.value == nil { usleep(LauncherTimings.testPoll.microseconds) }
		for _ in 0..<5 {
			usleep(LauncherTimings.testPoll.microseconds)
			if result.value == "waiting", let thread = waiting.value { pthread_kill(thread, SIGUSR2) }
		}
		say("x", on: pair[1])
		XCTAssertEqual(done.wait(timeout: .now() + 30), .success)
		XCTAssertEqual(result.value, "ready")
	}

	func testOnlyBytesCountAsProgress() throws {
		let before = ProcessInfo.processInfo.systemUptime - 5
		let connection = link(lastProgress: before)
		say("x", on: pair[1])
		XCTAssertEqual(try connection.receive(), Data("x".utf8))
		XCTAssertGreaterThan(connection.lastProgress, before + 4)
		XCTAssertEqual(shutdown(pair[1], Int32(SHUT_WR)), 0)
		connection.lastProgress = before
		XCTAssertNil(try connection.receive())
		XCTAssertEqual(connection.lastProgress, before)
	}

	func testARefusedWriteNamesWhichSideRefused() throws {
		Darwin.close(pair[1])
		pair[1] = -1
		assertFails(.io) { try self.link().send(Data("x".utf8)) }
		assertFails(.output) { try self.link().send(Data("x".utf8), fd: self.pair[0]) }
	}

	func testAReadTheSystemRefusesIsAFailedConnection() throws {
		let folder = Darwin.open(NSTemporaryDirectory(), O_RDONLY)
		defer { Darwin.close(folder) }
		assertFails(.io) { try self.link(folder).receive() }
	}

	func testALineIsAtMostItsLimit() throws {
		let split = link()
		split.buffered = Data("abc".utf8)
		say("\r\n", on: pair[1])
		XCTAssertEqual(try split.line(limit: 3), Data("abc".utf8))
		let long = link(idle: 2000)
		long.buffered = Data("abcd".utf8)
		assertFails(.protocolError) { try long.line(limit: 3) }
	}

	func testALastWordThatCannotBeWrittenWholeIsAFailure() throws {
		var pipes: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&pipes), 0)
		defer { pipes.forEach { Darwin.close($0) } }
		XCTAssertEqual(fcntl(pipes[1], F_SETFL, O_NONBLOCK), 0)
		var byte: UInt8 = 0
		while Darwin.write(pipes[1], &byte, 1) == 1 {}
		let connection = link(output: pipes[1])
		XCTAssertTrue(connection.close())
		pair[0] = -1
		assertFails(.output) { try connection.terminal(["a": 1]) }
	}

	func testASecondCloseLeavesLaterDescriptorsOpen() {
		let connection = link()
		XCTAssertTrue(connection.close())
		pair[0] = -1
		let later = (0..<4).map { _ in Darwin.open("/dev/null", O_RDONLY) }
		defer { later.forEach { Darwin.close($0) } }
		XCTAssertFalse(connection.close())
		for number in later { XCTAssertNotEqual(fcntl(number, F_GETFD), -1) }
	}

	func testACloseOfSomethingThatIsNoConnectionIsReported() {
		let file = Darwin.open("/dev/null", O_RDONLY)
		XCTAssertFalse(link(file).close())
	}

	// MARK: - The answer's own edges

	/// Plays the server: the whole answer waits before the request is written.
	/// - Parameter arrived: The answer is already read, so no line is cut between two reads.
	private func relayed(_ answer: Data, arrived: Bool = false) throws -> (tags: [UInt8], body: Data) {
		var pipes: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&pipes), 0)
		let said = pair[1], source = pipes[0], framed = ManagedLocked(Data()), read = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			var bytes = [UInt8](repeating: 0, count: 65_536)
			while true {
				let count = Darwin.read(source, &bytes, bytes.count)
				if count <= 0 { break }
				framed.change { $0.append(contentsOf: bytes.prefix(count)) }
			}
			read.signal()
		}
		let waiting = arrived ? Data() : answer
		Thread.detachNewThread {
			var offset = 0
			while offset < waiting.count {
				let count = waiting.withUnsafeBytes { Darwin.write(said, $0.baseAddress!.advanced(by: offset), waiting.count - offset) }
				if count <= 0 { break }
				offset += count
			}
			_ = shutdown(said, Int32(SHUT_WR))
		}
		let request = ManagedOllamaRequest(executable: "/x", sourceAlias: nil, device: 1, inode: 1, port: 11434, milliseconds: nil,
			idleMilliseconds: 1, expected: nil, method: "GET", path: "/p", headers: [], body: Data())
		let connection = link(output: pipes[1])
		if arrived { connection.buffered = answer }
		let result = Result { try ManagedOllamaAPIWorker.perform(request, connection: connection) }
		Darwin.close(pipes[1])
		XCTAssertEqual(read.wait(timeout: .now() + 30), .success)
		Darwin.close(source)
		try result.get()
		var rest = framed.value, tags: [UInt8] = [], body = Data()
		while rest.count >= 5 {
			let length = rest.prefix(4).reduce(0) { $0 << 8 | Int($1) }, start = rest.startIndex
			tags.append(rest[start + 4])
			if rest[start + 4] == 68 { body.append(Data(rest.dropFirst(5).prefix(length - 1))) }
			rest = Data(rest.dropFirst(4 + length))
		}
		return (tags, body)
	}

	private func relayed(_ text: String, arrived: Bool = false) throws -> (tags: [UInt8], body: Data) {
		try relayed(Data(text.utf8), arrived: arrived)
	}

	func testAStatusLineHoldsOneByteLessThanAPayload() throws {
		let start = "HTTP/1.1 200 ", longest = ManagedHTTPFrame.maximumPayload - 1 - start.utf8.count
		XCTAssertNoThrow(try relayed(start + String(repeating: "x", count: longest) + "\r\n\r\n", arrived: true))
		assertFails(.protocolError) { try self.relayed(start + String(repeating: "x", count: longest + 1) + "\r\n\r\n", arrived: true) }
	}

	func testTheStatusAndHeaderLinesTogetherStayUnderAPayload() throws {
		let start = "HTTP/1.1 200 ", header = "X:v"
		let longest = ManagedHTTPFrame.maximumPayload - 1 - start.utf8.count - header.utf8.count - 2
		let answer = { (count: Int) in start + String(repeating: "x", count: count) + "\r\n" + header + "\r\n\r\n" }
		XCTAssertNoThrow(try relayed(answer(longest), arrived: true))
		assertFails(.protocolError) { try self.relayed(answer(longest + 1), arrived: true) }
	}

	func testAHeaderValueStartsRightAfterItsColon() throws {
		XCTAssertEqual(try relayed("HTTP/1.1 200 OK\r\nContent-Encoding:identity\r\n\r\n").tags, [72])
	}

	func testAChunkSizeIsHexadecimalDigitsAlone() throws {
		let start = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
		XCTAssertEqual(try relayed(start + "A\r\n0123456789\r\n0\r\n\r\n").body, Data("0123456789".utf8))
		assertFails(.protocolError) { try self.relayed(start + "+1\r\nx\r\n0\r\n\r\n") }
	}

	func testAStatedLengthOfOneByteIsReadWhole() throws {
		XCTAssertEqual(try relayed("HTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\na").body, Data("a".utf8))
	}

	func testAnAnswerWithoutABodySendsNoBodyFrame() throws {
		XCTAssertEqual(try relayed("HTTP/1.1 200 OK\r\n\r\n").tags, [72])
	}
}
