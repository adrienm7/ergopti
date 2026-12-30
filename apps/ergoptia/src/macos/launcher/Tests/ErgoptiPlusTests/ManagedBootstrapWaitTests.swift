// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapWaitTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap Wait Tests
// DESCRIPTION:
// How the role of a fresh machine's download waits for its request, what a time
// already spent leaves alone, and the last names an exception list may cover.
// ==============================================================================

import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapWaitTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
			.appendingPathComponent("bootstrap-wait-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
			attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func bundledPolicy() throws -> Data {
		var shared = URL(fileURLWithPath: #filePath)
		for _ in 0..<5 { shared.deleteLastPathComponent() }
		return try Data(contentsOf: shared.appendingPathComponent("_shared/core/network/data/proxy_policy.json"))
	}

	// MARK: - The wait for the request

	private struct Answer: Equatable {
		let status: Int32
		let reason: String?
	}

	/// Runs the role on `input`; `before` is the last thing done on this thread.
	private func role(_ input: Int32, milliseconds: Int, before: () -> Void = {}) throws -> Answer {
		let path = folder.appendingPathComponent("answer")
		FileManager.default.createFile(atPath: path.path, contents: nil)
		let handle = try FileHandle(forWritingTo: path), policy = try bundledPolicy()
		let arguments = ["launcher", ManagedBootstrapDownload.flag, String(milliseconds)]
		before()
		let status = ManagedBootstrapDownload.run(arguments: arguments, input: input, output: handle,
			policyBytes: { policy }, download: { _, _, _ in "complete" })
		try handle.close()
		let line = try? JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String: Any]
		return Answer(status: status, reason: line?["reason"] as? String)
	}

	private func request(_ milliseconds: Int) throws -> Data {
		try JSONSerialization.data(withJSONObject: ["version": 1, "url": "https://a.example/f",
			"sha256": String(repeating: "0", count: 64), "output": "/o/f", "timeout_ms": milliseconds] as [String: Any])
	}

	private func makePipe(_ bytes: Data = Data(), ended: Bool = false) -> (read: Int32, write: Int32) {
		var ends: [Int32] = [-1, -1]
		XCTAssertEqual(pipe(&ends), 0)
		_ = bytes.withUnsafeBytes { Darwin.write(ends[1], $0.baseAddress, bytes.count) }
		if ended { Darwin.close(ends[1]) }
		return (ends[0], ends[1])
	}

	func testTheShortestBudgetIsAdmitted() throws {
		let silent = makePipe()
		defer { Darwin.close(silent.read); Darwin.close(silent.write) }
		XCTAssertEqual(try role(silent.read, milliseconds: 1), Answer(status: 75, reason: "deadline"))
	}

	/// The role sleeps until its request comes: it does not ask again and again.
	func testASilentInputCostsNoProcessorTime() throws {
		let silent = makePipe()
		defer { Darwin.close(silent.read); Darwin.close(silent.write) }
		let milliseconds = 1000, began = ProcessInfo.processInfo.systemUptime
		var before = timespec(), after = timespec()
		XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &before), 0)
		XCTAssertEqual(try role(silent.read, milliseconds: milliseconds), Answer(status: 75, reason: "deadline"))
		XCTAssertEqual(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &after), 0)
		let used = Double(after.tv_sec - before.tv_sec) * 1000 + Double(after.tv_nsec - before.tv_nsec) / 1_000_000
		XCTAssertLessThan(used, Double(milliseconds) / 4)
		XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - began, Double(milliseconds) / 1000, "never before its time")
	}

	func testAnInterruptedWaitStillReadsTheRequest() throws {
		let late = makePipe(), bytes = try request(30_000)
		defer { Darwin.close(late.read) }
		let answer = try InterruptedCall.during({ try self.role(late.read, milliseconds: 30_000) }, release: {
			_ = bytes.withUnsafeBytes { Darwin.write(late.write, $0.baseAddress!, bytes.count) }
			Darwin.close(late.write)
		})
		XCTAssertEqual(answer, Answer(status: 0, reason: "complete"))
	}

	/// An interruption left by an earlier call says nothing of this one.
	func testAnOlderInterruptionDelaysNothing() throws {
		let ready = makePipe(try request(2000), ended: true)
		defer { Darwin.close(ready.read) }
		XCTAssertEqual(try role(ready.read, milliseconds: 2000) { errno = EINTR }, Answer(status: 0, reason: "complete"))
	}

	/// With no file allowed any more, Linux refuses the wait itself.
	func testAWaitTheSystemRefusesIsAProtocolFailure() throws {
		let ready = makePipe(try request(2000), ended: true)
		defer { Darwin.close(ready.read) }
		var usual = rlimit()
		XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &usual), 0)
		var none = usual
		none.rlim_cur = 0
		func refusedWait() -> Bool {
			var probe = pollfd(fd: ready.read, events: Int16(POLLIN), revents: 0)
			setrlimit(RLIMIT_NOFILE, &none)
			defer { setrlimit(RLIMIT_NOFILE, &usual) }
			return poll(&probe, 1, 0) < 0
		}
		try XCTSkipUnless(refusedWait(), "this system waits without a file allowed")
		// The answer is written before the limit is lifted, and read after.
		let path = folder.path + "/refused", policy = try bundledPolicy()
		FileManager.default.createFile(atPath: path, contents: nil)
		let handle = try XCTUnwrap(FileHandle(forWritingAtPath: path))
		let arguments = ["launcher", ManagedBootstrapDownload.flag, "2000"]
		// Asked first: what the code loads once must be open before no file is allowed.
		XCTAssertTrue(ManagedBootstrapDownload.handles(arguments: arguments))
		setrlimit(RLIMIT_NOFILE, &none)
		let status = ManagedBootstrapDownload.run(arguments: arguments,
			input: ready.read, output: handle, policyBytes: { policy }, download: { _, _, _ in "complete" })
		setrlimit(RLIMIT_NOFILE, &usual)
		try handle.close()
		XCTAssertEqual(status, 74)
		XCTAssertTrue(try String(contentsOfFile: path, encoding: .utf8).contains("\"protocol\""))
	}

	/// The rest of an input that is refused belongs to its next reader, from a whole page on.
	func testAnInputOverItsLimitIsReadByWholePages() throws {
		let path = folder.path + "/long"
		try Data(repeating: 32, count: 80_000).write(to: URL(fileURLWithPath: path))
		let long = Darwin.open(path, O_RDONLY)
		defer { Darwin.close(long) }
		XCTAssertEqual(try role(long, milliseconds: 30_000), Answer(status: 74, reason: "protocol"))
		XCTAssertEqual(lseek(long, 0, SEEK_CUR), 65_536 + 4096)
	}

	// MARK: - A time that ends

	private func frame(_ tag: UInt8, _ fields: [String: Any]) -> Data {
		ManagedHTTPFrame.encode(tag: tag, bytes: try! JSONSerialization.data(withJSONObject: fields))!
	}

	func testATimeAlreadySpentTouchesNoFolder() {
		let late = ManagedBootstrapRequest(url: URL(string: "https://a.example/f")!, sha256: "",
			output: folder.path + "/absent/archive", timeoutMilliseconds: 1000, idleTimeoutMilliseconds: nil, size: nil)
		let answer = ManagedBootstrapDownload.execute(late, policy: ManagedBootstrapPolicy(maximumSelections: 8, maximumRedirects: 2),
			started: ProcessInfo.processInfo.systemUptime - 60, environment: [:], settingsProvider: { nil }) { _, _, _ in 1 }
		XCTAssertEqual(answer, "deadline", "the missing folder was not even asked for")
	}

	/// A budget so long that the clock stands still beside it: it is spent when nothing is left, not one tick later.
	func testABudgetSpentToTheLastTickTouchesNoFolder() throws {
		let budget = Double(Int.max) / 1000, tick = budget.ulp
		func left() -> TimeInterval { budget - (ProcessInfo.processInfo.systemUptime - started) }
		// Early in a tick, so that nothing moves before the answer.
		while ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: tick) > tick / 8 { usleep(LauncherTimings.testPoll.microseconds) }
		let started = (ProcessInfo.processInfo.systemUptime / tick).rounded(.down) * tick - budget
		XCTAssertEqual(left(), 0)
		let request = ManagedBootstrapRequest(url: URL(string: "https://a.example/f")!, sha256: "",
			output: folder.path + "/absent/archive", timeoutMilliseconds: Int.max, idleTimeoutMilliseconds: nil, size: nil)
		XCTAssertEqual(ManagedBootstrapDownload.execute(request, policy: ManagedBootstrapPolicy(maximumSelections: 8, maximumRedirects: 2),
			started: started, environment: [:], settingsProvider: { nil }) { _, _, _ in 1 }, "deadline")
	}

	/// The bytes arrive in time, their second reading does not end in time.
	func testATimeThatEndsDuringTheCheckIsCalledADeadline() throws {
		let block = Data(repeating: 7, count: ManagedHTTPFrame.maximumPayload - 1), blocks = 600, milliseconds = 3000
		var hash = SHA256()
		for _ in 0..<blocks { hash.update(data: block) }
		let request = ManagedBootstrapRequest(url: URL(string: "https://a.example/f")!,
			sha256: hash.finalize().map { String(format: "%02x", $0) }.joined(), output: folder.path + "/archive",
			timeoutMilliseconds: milliseconds, idleTimeoutMilliseconds: nil, size: nil)
		let started = ProcessInfo.processInfo.systemUptime, margin = 0.02
		let answer = ManagedBootstrapDownload.execute(request, policy: ManagedBootstrapPolicy(maximumSelections: 8, maximumRedirects: 2),
			started: started, environment: [:], settingsProvider: { nil }) { _, _, send in
			_ = send(self.frame(72, ["version": 1, "status": 200, "headers": [[String]]()]))
			for _ in 0..<blocks { _ = send(ManagedHTTPFrame.encode(tag: 68, bytes: block)!) }
			_ = send(self.frame(67, ["version": 1, "success": true, "reason": "complete"]))
			let last = started + Double(milliseconds) / 1000 - margin
			while ProcessInfo.processInfo.systemUptime < last { usleep(LauncherTimings.testFastPoll.microseconds) }
			return 0
		}
		XCTAssertEqual(answer, "deadline")
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
	}

	// MARK: - The names an exception list covers

	private func direct(_ url: String, _ list: String? = nil) throws -> Bool {
		let policy = try XCTUnwrap(ManagedBootstrapPolicy.parse(try bundledPolicy()))
		return policy.direct(try XCTUnwrap(URL(string: url), url), environment: list.map { ["no_proxy": $0] } ?? [:])
	}

	func testWithoutAListNoOtherNameIsDirect() throws {
		XCTAssertFalse(try direct("https://mutated/f"))
	}

	/// Brackets are taken away together or not at all.
	func testABracketAloneBelongsToTheName() throws {
		XCTAssertTrue(try direct("https://%5Bcorp.example%5D/f", "corp.example"))
		XCTAssertFalse(try direct("https://%5Bcorp.examplex/f", "corp.example"))
		XCTAssertFalse(try direct("https://xcorp.example%5D/f", "corp.example"))
		XCTAssertFalse(try direct("https://corp.example/f", "xcorp.example%5D"))
		XCTAssertFalse(try direct("https://corp.example/f", "%5Bcorp.examplex"))
	}

	/// The bytes of the second name are no text, so the address has a password and no name.
	func testAListedPasswordCoversNoName() throws {
		for listed in [":secret@corp.example", "%FF:secret@corp.example"] {
			XCTAssertFalse(try direct("https://corp.example/f", listed), listed)
		}
	}
}
