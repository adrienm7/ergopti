// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPRoleInputTests.swift

// ==============================================================================
// MODULE: Managed HTTP Role Input Tests
// DESCRIPTION:
// The transport's role run in this process: its input and its output wait, are
// interrupted or never end, and its watch over the budget stops with it.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPRoleInputTests: XCTestCase {
	private func makePipe() -> (read: Int32, write: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		for end in ends { XCTAssertEqual(fcntl(end, F_SETFD, FD_CLOEXEC), 0) }
		return (ends[0], ends[1])
	}

	/// Runs `body` with these descriptors in the place of the standard input and output.
	private func with<Answer>(input: Int32, output: Int32? = nil, _ body: () throws -> Answer) rethrows -> Answer {
		fflush(nil)
		let savedInput = dup(STDIN_FILENO), savedOutput = dup(STDOUT_FILENO), savedPipe = signal(SIGPIPE, SIG_IGN)
		dup2(input, STDIN_FILENO)
		if let output { dup2(output, STDOUT_FILENO) }
		defer {
			dup2(savedInput, STDIN_FILENO); dup2(savedOutput, STDOUT_FILENO)
			Darwin.close(savedInput); Darwin.close(savedOutput)
			signal(SIGPIPE, savedPipe)
		}
		return try body()
	}

	private func role(idle: String = "5", budget: String = "none") -> Int32 {
		ManagedHTTPWorker.run(arguments: ["launcher", ManagedHTTPWorker.flag, idle, budget])
	}

	private func request() throws -> Data {
		try JSONSerialization.data(withJSONObject: ["version": 1, "url": "http://127.0.0.1:1/a", "method": "GET",
			"headers": [[String]](), "timeout": NSNull(), "idle_timeout": 5, "direct": true] as [String: Any])
	}

	/// The words that follow an interruption are read once, and their end is an end.
	func testAnInterruptedReadGoesOnToTheEndOfTheInput() throws {
		let feed = makePipe(), silent = makePipe()
		defer { [feed.read, silent.read, silent.write].forEach { Darwin.close($0) } }
		let status = try with(input: feed.read, output: silent.write) {
			try InterruptedCall.during({ self.role() }, release: {
				_ = Darwin.write(feed.write, "{}", 2)
				Darwin.close(feed.write)
			})
		}
		XCTAssertEqual(status, 64, "the whole input is not a request")
	}

	/// One byte over the limit is refused without waiting for an end that may never come.
	func testAnInputOverItsLimitIsRefusedWhileItIsStillOpen() {
		let feed = makePipe(), bytes = [UInt8](repeating: 32, count: 65_537)
		defer { Darwin.close(feed.read); Darwin.close(feed.write) }
		Thread.detachNewThread { _ = bytes.withUnsafeBytes { Darwin.write(feed.write, $0.baseAddress!, bytes.count) } }
		XCTAssertEqual(with(input: feed.read) { self.role(budget: "5") }, 64)
	}

	/// The rest of an input that is refused belongs to its next reader, from a whole page on.
	func testAnInputOverItsLimitIsReadByWholePages() throws {
		let path = NSTemporaryDirectory() + "http-input-" + UUID().uuidString
		try Data(repeating: 32, count: 80_000).write(to: URL(fileURLWithPath: path))
		defer { unlink(path) }
		let long = Darwin.open(path, O_RDONLY)
		defer { Darwin.close(long) }
		XCTAssertEqual(with(input: long) { self.role() }, 64)
		XCTAssertEqual(lseek(long, 0, SEEK_CUR), 65_536 + 4096)
	}

	/// The answer waits behind a full pipe, is interrupted, then arrives once and whole.
	func testAnInterruptedAnswerIsWrittenOnce() throws {
		let feed = makePipe(), answer = makePipe(), bytes = try request()
		_ = bytes.withUnsafeBytes { Darwin.write(feed.write, $0.baseAddress!, bytes.count) }
		Darwin.close(feed.write)
		_ = fcntl(answer.write, F_SETFL, O_NONBLOCK)
		let block = [UInt8](repeating: 7, count: 4096)
		var filled = 0
		while case let count = Darwin.write(answer.write, block, block.count), count > 0 { filled += count }
		_ = fcntl(answer.write, F_SETFL, 0)
		let heard = ManagedLocked<Data>(Data()), ended = DispatchSemaphore(value: 0)
		// Without its policy beside it, the role refuses on the thread that called it.
		let status = try with(input: feed.read, output: answer.write) {
			try InterruptedCall.during({ self.role() }, release: {
				Thread.detachNewThread {
					var part = [UInt8](repeating: 0, count: 65_536)
					while case let count = Darwin.read(answer.read, &part, part.count), count > 0 {
						heard.change { $0.append(contentsOf: part.prefix(count)) }
					}
					ended.signal()
				}
			})
		}
		Darwin.close(answer.write)
		ended.wait()
		Darwin.close(answer.read)
		Darwin.close(feed.read)
		XCTAssertEqual(status, 78)
		let frame = heard.value.dropFirst(filled)
		XCTAssertEqual(frame.prefix(4).reduce(0) { $0 << 8 | Int($1) }, frame.count - 4, "one frame, once")
		let fields = try JSONSerialization.jsonObject(with: Data(frame.dropFirst(5))) as? [String: Any]
		XCTAssertEqual(fields?["native_refusal_stage"] as? String, "native_policy_load")
	}
}
