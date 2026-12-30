// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedOllamaAnswerTests.swift

// ==============================================================================
// MODULE: Managed Ollama Answer Tests
// DESCRIPTION:
// What the local model server answers, byte by byte over a real socket: what is
// relayed, what is refused, and that neither silence nor a cancelled request
// holds the worker.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedOllamaAnswerTests: XCTestCase {
	private var files = 0
	override func setUp() { files = openFileCount() }
	override func tearDown() { XCTAssertEqual(openFileCount(), files) }

	private struct Heard { var sent = "", frames: [(tag: UInt8, bytes: Data)] = [], failure: ManagedOllamaFailure? }

	private func request(body: String = "") -> ManagedOllamaRequest {
		ManagedOllamaRequest(executable: "/x", sourceAlias: nil, device: 1, inode: 1, port: 11434, milliseconds: nil, idleMilliseconds: 1, expected: nil,
							 method: "POST", path: "/api/pull", headers: [("X-One", "1"), ("X-Two", "2")], body: Data(body.utf8))
	}
	/// Plays the server: it answers these pieces and hangs up, unless it stays.
	private func exchange(_ pieces: [Data], body: String = "", idle: Int = 20_000, budget: TimeInterval? = 20, stays: Bool = false, cancelled: Bool = false,
						  output: Int32? = nil) throws -> Heard {
		var pair: [Int32] = [-1, -1], pipes: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0); XCTAssertEqual(pipe(&pipes), 0)
		for descriptor in pair + pipes { XCTAssertEqual(fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK), 0) }
		var heard = Heard(), said = Data(), framed = Data(), ended = false
		let cancellation = ManagedOllamaCancellation(), now = ProcessInfo.processInfo.systemUptime
		if cancelled { cancellation.set() }
		let connection = ManagedOllamaConnection(pair[0], output: output ?? pipes[1], deadline: budget.map { now + $0 }, idleMilliseconds: idle, lastProgress: now,
												 parent: getppid(), cancellation: cancellation)
		let request = request(body: body), done = DispatchSemaphore(value: 0), lock = NSLock()
		Thread.detachNewThread {
			var failure: ManagedOllamaFailure?
			do { try ManagedOllamaAPIWorker.perform(request, connection: connection) } catch { failure = error as? ManagedOllamaFailure }
			lock.lock(); heard.failure = failure; ended = true; lock.unlock()
			done.signal()
		}
		var pending = pieces.reduce(Data(), +), hungUp = false, last = false
		while !last {
			lock.lock(); last = ended; lock.unlock()
			for source in [pair[1], pipes[0]] {
				var bytes = [UInt8](repeating: 0, count: 65_536)
				let count = Darwin.read(source, &bytes, bytes.count)
				if count > 0 { if source == pair[1] { said.append(contentsOf: bytes.prefix(count)) } else { framed.append(contentsOf: bytes.prefix(count)) } }
			}
			// Nothing is answered before the request came whole.
			if String(decoding: said, as: UTF8.self).contains("\r\n\r\n" + body) {
				if !pending.isEmpty {
					let count = pending.withUnsafeBytes { Darwin.write(pair[1], $0.baseAddress!, $0.count) }
					if count > 0 { pending = Data(pending.dropFirst(count)) }
				} else if !hungUp && !stays { hungUp = true; _ = shutdown(pair[1], Int32(SHUT_WR)) }
			}
			usleep(LauncherTimings.testFastPoll.microseconds)
		}
		done.wait()
		var rest = [UInt8](repeating: 0, count: 200_000)
		let count = Darwin.read(pipes[0], &rest, rest.count)
		if count > 0 { framed.append(contentsOf: rest.prefix(count)) }
		XCTAssertTrue(connection.close()); XCTAssertFalse(connection.close(), "once")
		for descriptor in [pair[1], pipes[0], pipes[1]] { Darwin.close(descriptor) }
		heard.sent = String(decoding: said, as: UTF8.self)
		while framed.count >= 5 {
			let start = framed.startIndex, length = framed.prefix(4).reduce(0) { $0 << 8 | Int($1) }
			heard.frames.append((framed[start + 4], Data(framed.dropFirst(5).prefix(length - 1))))
			framed = Data(framed.dropFirst(4 + length))
		}
		return heard
	}
	private func answer(_ text: String) throws -> Heard { try exchange([Data(text.utf8)]) }
	private func body(_ heard: Heard) -> Data { heard.frames.filter { $0.tag == 68 }.reduce(Data()) { $0 + $1.bytes } }
	private func head(_ heard: Heard) throws -> [String: Any] {
		XCTAssertEqual(heard.frames.first?.tag, 72)
		return try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(heard.frames.first).bytes) as? [String: Any])
	}
	private func assertRefuses(_ text: String, headed: Bool = false, _ name: String = "", line: UInt = #line) throws {
		let heard = try answer(text)
		XCTAssertEqual(heard.failure, .protocolError, name.isEmpty ? text : name, line: line)
		XCTAssertEqual(heard.frames.contains { $0.tag == 72 }, headed, name.isEmpty ? text : name, line: line)
	}

	func testTheRequestIsWrittenWholeAndTheAnswerRelayed() throws {
		let heard = try exchange([Data("HTTP/1.1 201 Created here\r\nContent-Length: 6\r\nX-A:  b \r\nx-Z9-: \t\u{7e} \r\n\r\none".utf8), Data("TWO".utf8)], body: "{\"n\":1}")
		XCTAssertNil(heard.failure)
		XCTAssertEqual(heard.sent, "POST /api/pull HTTP/1.1\r\nHost: 127.0.0.1:11434\r\nConnection: close\r\nAccept-Encoding: identity\r\n"
			+ "Content-Type: application/json\r\nContent-Length: 7\r\nX-One: 1\r\nX-Two: 2\r\n\r\n{\"n\":1}")
		let head = try head(heard)
		XCTAssertEqual(Set(head.keys), ["version", "status", "headers"])
		XCTAssertEqual(head["version"] as? Int, 1); XCTAssertEqual(head["status"] as? Int, 201)
		XCTAssertEqual(head["headers"] as? [[String]], [["Content-Length", "6"], ["X-A", "b"], ["x-Z9-", "~"]])
		XCTAssertEqual(body(heard), Data("oneTWO".utf8))
	}

	func testTheThreeLengthsOfAnAnswer() throws {
		let start = "HTTP/1.0 200 OK\r\n", large = Data((0..<150_000).map { UInt8(truncatingIfNeeded: $0 / 5) })
		for (name, pieces) in [
			("stated", [Data((start + "content-length: 150000\r\n\r\n").utf8), large]),
			("chunked", [Data((start + "Transfer-Encoding: Chunked\r\n\r\n249F0\r\n").utf8), large, Data("\r\n0\r\n\r\n".utf8)]),
			("until it hangs up", [Data((start + "\r\n").utf8), large]),
		] {
			let heard = try exchange(pieces)
			XCTAssertNil(heard.failure, name)
			XCTAssertEqual(body(heard), large, name)
			XCTAssertTrue(heard.frames.allSatisfy { $0.bytes.count <= 65_535 }, name)
		}
		XCTAssertEqual(body(try answer(start + "Transfer-Encoding: chunked\r\n\r\n00a\r\n0123456789\r\nF\r\n0123456789abcde\r\n0\r\n\r\n")), Data("01234567890123456789abcde".utf8))
		let empty = try answer(start + "Content-Length: 0\r\n\r\n")
		XCTAssertNil(empty.failure); XCTAssertEqual(empty.frames.count, 1)
	}

	func testAWrongFirstLineIsRefused() throws {
		for line in ["HTTP/2 200 OK", "HTTP/1.1", "HTTP/1.1 ", "HTTP/1.1 2x0 OK", "HTTP/1.1 199 no", "HTTP/1.1 600 no", "HTTP/1.1 300 x", "HTTP/1.1 302 x", "HTTP/1.1 399 x", ""] {
			try assertRefuses(line + "\r\n\r\n")
		}
		for status in [200, 299, 400, 599] { XCTAssertNil(try answer("HTTP/1.1 \(status)\r\n\r\n").failure, "\(status)") }
		try assertRefuses("HTTP/1.1 200 OK", "no line end")
	}

	func testAWrongHeaderIsRefused() throws {
		for line in ["no colon", ": empty", "a b: c", "a_b: c", "a@: c", "a[: c", "a{: c", "a`: c", "a/: c", "X: \u{7f}", "X: \u{1f}", "X: \u{8}", "X: \u{a}", "X: é",
					 "Content-Length: ", "Content-Length: -1", "Content-Length: +1", "Content-Length: 1:", "Content-Length: 9223372036854775808",
					 "Content-Length: 1\r\nContent-Length: 1", "Transfer-Encoding: gzip", "Transfer-Encoding: chunked\r\nTransfer-Encoding: chunked",
					 "Transfer-Encoding: chunked\r\nContent-Length: 1", "Content-Encoding: gzip"] {
			try assertRefuses("HTTP/1.1 200 OK\r\n\(line)\r\n\r\n")
		}
		XCTAssertNil(try answer("HTTP/1.1 200 OK\r\nContent-Encoding: Identity\r\nAZaz09-: \t x\r\n\r\n").failure)
	}

	func testTheHeadersAreBounded() throws {
		let start = "HTTP/1.1 200 OK\r\n"
		func many(_ count: Int) -> String { start + (0..<count).map { "X-\($0): 1\r\n" }.joined() + "\r\n" }
		XCTAssertNil(try answer(many(128)).failure)
		try assertRefuses(many(129), "129 headers")
		let half = String(repeating: "a", count: 32_800)
		XCTAssertNil(try answer(start + "X: \(half)\r\n\r\n").failure)
		try assertRefuses(start + "X: \(half)\r\nY: \(half)\r\n\r\n", "two large headers")
		try assertRefuses("HTTP/1.1 200 " + String(repeating: "x", count: 70_000), "an endless line")
	}

	func testAWrongChunkIsRefused() throws {
		let start = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n"
		for text in ["\r\nx", "g\r\nx", "G\r\nx", "-1\r\nx", "1;a\r\nx\r\n0\r\n\r\n", "1\r\nxy\r\n0\r\n\r\n", "1\r\nx\r\n0\r\nTrailer: x\r\n\r\n", "2\r\nx", "1\r\nx\r\n", "",
					 "10000000000000000\r\nx", "0\r\n\r\nmore", String(repeating: "0", count: 129) + "\r\n\r\n", ":\r\nx", "@\r\nx", "`\r\nx"] {
			try assertRefuses(start + text, headed: true)
		}
		XCTAssertNil(try answer(start + String(repeating: "0", count: 128) + "\r\n\r\n").failure)
		try assertRefuses("HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nab", headed: true)
		try assertRefuses("HTTP/1.1 200 OK\r\nContent-Length: 1\r\n\r\nab", headed: true)
	}

	func testSilenceAndCancellationEndIt() throws {
		let start = Data("HTTP/1.1 200 OK\r\n\r\na".utf8)
		let quiet = try exchange([start], idle: 300, budget: nil, stays: true)
		XCTAssertEqual(quiet.failure, .timeout); XCTAssertEqual(body(quiet), Data("a".utf8))
		XCTAssertEqual(try exchange([start], budget: 0.3, stays: true).failure, .timeout)
		XCTAssertEqual(try exchange([start], cancelled: true).failure, .cancelled)
		XCTAssertEqual(try exchange([start], cancelled: true).sent, "")
	}

	func testAnAnswerNobodyReadsIsItsOwnFailure() throws {
		var pipes: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&pipes), 0)
		Darwin.close(pipes[0])
		defer { Darwin.close(pipes[1]) }
		let before = signal(SIGPIPE, SIG_IGN)
		defer { signal(SIGPIPE, before) }
		XCTAssertEqual(try exchange([Data("HTTP/1.1 200 OK\r\n\r\n".utf8)], output: pipes[1]).failure, .output)
	}

	func testTheLastWordComesOnlyAfterTheConnectionIsClosed() throws {
		var pair: [Int32] = [-1, -1], pipes: [Int32] = [-1, -1]
		XCTAssertEqual(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair), 0); XCTAssertEqual(pipe(&pipes), 0)
		defer { for descriptor in [pair[1], pipes[0], pipes[1]] { Darwin.close(descriptor) } }
		let connection = ManagedOllamaConnection(pair[0], output: pipes[1], deadline: nil, idleMilliseconds: 1000, lastProgress: 0, parent: getppid(), cancellation: .init())
		XCTAssertThrowsError(try connection.terminal(["a": 1])) { XCTAssertEqual($0 as? ManagedOllamaFailure, .output) }
		XCTAssertTrue(connection.close())
		func word(_ frame: Int) -> [String: Any] { ["a": String(repeating: "x", count: frame - 5 - 8)] }
		XCTAssertThrowsError(try connection.terminal(word(513)))
		XCTAssertNoThrow(try connection.terminal(word(512)))
		var bytes = [UInt8](repeating: 0, count: 2048)
		XCTAssertEqual(Darwin.read(pipes[0], &bytes, bytes.count), 512)
		XCTAssertEqual(bytes[4], 67)
	}
}
