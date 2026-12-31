// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedBootstrapSystemAnswerTests.swift

// ==============================================================================
// MODULE: Managed Bootstrap System Answer Tests
// DESCRIPTION:
// A fresh machine's download when the system refuses its waiting file, when that
// file or its folder is another one at the second look, and when the time ends to
// the very instant. A file that is not the one that was checked is never kept.
// ==============================================================================

#if os(Linux)
import CryptoKit
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedBootstrapSystemAnswerTests: XCTestCase {
	private var folder: URL!
	private let body = Data("artifact".utf8)
	private var output: String { folder.path + "/archive" }
	private var digest: String { SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined() }

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
			.appendingPathComponent("bootstrap-answers-" + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	private func isWaiting(_ subject: SystemSubject) -> Bool { subject.place.contains("/.ergopti-bootstrap.") }

	// ================================
	// ===== 1.1) The waiting file =====
	// ================================

	func testAFolderOfAnotherUserIsRefused() {
		let other = Int(getuid()) + 1
		XCTAssertNil(SystemAnswer.during({ $0.give(.user, .value(other)) }) { _ in ManagedBootstrapSpool(output: output) })
		XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
	}

	func testAFileTheSystemDoesNotDescribeIsClosedWithItsFolder() {
		_ = SystemAnswer.during { _ in ManagedBootstrapSpool(output: output)?.close(success: false) }
		let files = steadyOpenFileCount()
		XCTAssertNil(SystemAnswer.during({ $0.give(.fstat, when: isWaiting, .error(EIO)) }) { _ in ManagedBootstrapSpool(output: output) })
		assertOpenFiles(comeBackTo: files, "the file and its folder")
	}

	private func written() throws -> ManagedBootstrapSpool {
		let spool = try XCTUnwrap(ManagedBootstrapSpool(output: output))
		XCTAssertTrue(spool.write(body, remaining: { 1 }))
		return spool
	}
	/// Whether a file is found good when the looks of `call` are answered so.
	private func isVerified(_ call: AnsweredCall? = nil, at turns: ClosedRange<Int> = 1...Int.max, _ change: @escaping (inout stat) -> Void = { _ in }) throws -> Bool {
		let spool = try written()
		defer { XCTAssertTrue(spool.close(success: false)) }
		return SystemAnswer.during({ answers in if let call { answers.give(call, at: turns, .status(change)) } }) { _ in
			spool.verify(digest: digest, bytes: Int64(body.count), remaining: { 1 })
		}
	}

	/// The name must lead to the very file that was written: same disk, same number.
	func testANameThatLeadsToAnotherFileIsRefused() throws {
		XCTAssertTrue(try isVerified())
		XCTAssertFalse(try isVerified(.fstatat) { $0.st_dev += 1 })
		XCTAssertFalse(try isVerified(.fstatat) { $0.st_ino += 1 })
		XCTAssertFalse(try isVerified(.fstatat) { $0.st_mode = S_IFLNK | 0o600 })
	}

	func testAPathThatLeadsToAnotherFolderIsRefused() throws {
		XCTAssertFalse(try isVerified(.lstat) { $0.st_dev += 1 })
		XCTAssertFalse(try isVerified(.lstat) { $0.st_ino += 1 })
		XCTAssertFalse(try isVerified(.lstat) { $0.st_mode = S_IFLNK | 0o700 })
	}

	/// What changed while the file was read makes its digest say nothing.
	func testAFileThatChangedWhileItWasReadIsRefused() throws {
		let changes: [(String, (inout stat) -> Void)] = [("size", { $0.st_size += 1 }), ("disk", { $0.st_dev += 1 }), ("number", { $0.st_ino += 1 }),
			("second written", { $0.st_mtim.tv_sec += 1 }), ("instant written", { $0.st_mtim.tv_nsec ^= 1 }),
			("second changed", { $0.st_ctim.tv_sec += 1 }), ("instant changed", { $0.st_ctim.tv_nsec ^= 1 })]
		for (name, change) in changes { XCTAssertFalse(try isVerified(.fstat, at: 2...2, change), name) }
	}

	/// Published, then replaced before the look that confirms it.
	func testAPublishedNameThatLeadsElsewhereIsNoSuccess() throws {
		let spool = try written()
		XCTAssertFalse(SystemAnswer.during({ $0.give(.fstatat, when: { $0.text == "archive" }, .error(ENOENT)) }) { _ in
			spool.publish(bytes: Int64(body.count), remaining: { 1 })
		})
		XCTAssertTrue(spool.close(success: false))
		XCTAssertFalse(FileManager.default.fileExists(atPath: output))
	}

	// =============================
	// ===== 1.2) The transfer =====
	// =============================

	private let policy = ManagedBootstrapPolicy(maximumSelections: 3, maximumRedirects: 3)
	private func request() -> ManagedBootstrapRequest {
		ManagedBootstrapRequest(url: URL(string: "https://a.example/f")!, sha256: digest, output: output,
			timeoutMilliseconds: 20_000, idleTimeoutMilliseconds: nil, size: Int64(body.count))
	}
	private func send(_ native: ManagedHTTPRequest, _ receive: (Data) -> Bool) -> Int32 {
		for (tag, object) in [(72, ["version": 1, "status": 200, "headers": [[String]]()]), (68, nil),
			(67, ["version": 1, "success": true, "reason": "complete"])] as [(UInt8, [String: Any]?)] {
			let bytes = object.map { try! JSONSerialization.data(withJSONObject: $0) } ?? body
			_ = receive(ManagedHTTPFrame.encode(tag: tag, bytes: bytes)!)
		}
		return 0
	}

	/// Without a replacement, the shipped transport carries it, from the first request to the file in its place.
	func testTheShippedTransportBringsTheFile() throws {
		let reason = ChosenTransport.during({ $0.answer(); $0.give(self.body); $0.finish() }) {
			ManagedBootstrapDownload.execute(request(), policy: policy, environment: [:], settingsProvider: { nil })
		}
		XCTAssertEqual(reason, "complete")
		XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: output)), body)
	}

	/// Nothing is asked of the network at the instant the time is over.
	func testNothingIsSentAtTheInstantOfTheEnd() throws {
		var hour = 1_000.0, sent = 0
		let reason = SystemAnswer.during({ answers in
			answers.pass { _ in hour }
			answers.give(.user, .before { _ in hour = 1_020 })
		}) { _ in
			ManagedBootstrapDownload.execute(request(), policy: policy, started: 1_000, environment: [:],
				transport: { native, _, receive in sent += 1; return self.send(native, receive) })
		}
		XCTAssertEqual(reason, "deadline")
		XCTAssertEqual(sent, 0)
	}

	/// A file in its place when the time ends is taken away again: its caller was told it is late.
	func testAFileThatArrivesAtTheInstantOfTheEndIsLate() throws {
		var looks = Int.max
		let reason = SystemAnswer.during({ answers in
			answers.pass { _ in looks -= 1; return looks < 0 ? 1_020 : 1_000 }
			// After its folder is flushed, the publication looks at the time once more.
			answers.give(.fsync, when: { $0.place == self.folder.path }, .before { _ in looks = min(looks, 1) })
		}) { _ in
			ManagedBootstrapDownload.execute(request(), policy: policy, started: 1_000, environment: [:],
				transport: { native, _, receive in self.send(native, receive) })
		}
		XCTAssertEqual(reason, "deadline")
		XCTAssertFalse(FileManager.default.fileExists(atPath: output))
	}

	// =========================
	// ===== 1.3) The role =====
	// =========================

	private func role(_ prepare: (SystemAnswer) -> Void) throws -> (status: Int32, waits: [Int]) {
		var ends: [Int32] = [-1, -1], waits: [Int] = []
		XCTAssertEqual(pipe(&ends), 0)
		defer { Darwin.close(ends[0]) }
		let bytes = try JSONSerialization.data(withJSONObject: ["version": 1, "url": "https://a.example/f",
			"sha256": digest, "output": output, "timeout_ms": 20_000] as [String: Any])
		_ = bytes.withUnsafeBytes { Darwin.write(ends[1], $0.baseAddress!, bytes.count) }
		Darwin.close(ends[1])
		let policy = Data(contentsOfShared: "core/network/data/proxy_policy.json")
		let answer = folder.appendingPathComponent("answer")
		XCTAssertTrue(FileManager.default.createFile(atPath: answer.path, contents: nil))
		let handle = try FileHandle(forWritingTo: answer)
		defer { try? handle.close() }
		let status = SystemAnswer.during({ answers in
			answers.give(.poll, .before { waits.append($0.size) })
			prepare(answers)
		}) { _ in
			ManagedBootstrapDownload.run(arguments: ["launcher", ManagedBootstrapDownload.flag, "20000"], input: ends[0], output: handle,
				policyBytes: { policy }, download: { _, _, _ in "complete" })
		}
		return (status, waits)
	}

	/// The time given in milliseconds is that time, neither more nor less.
	func testTheWaitForARequestLastsWhatWasGiven() throws {
		var hour = 1_000.0
		let waited = try role { answers in
			answers.pass { _ in hour }
			answers.give(.poll, at: 1...1, .before { _ in hour = 1_019.99 })
			answers.give(.poll, at: 1...1, .value(0))
		}
		XCTAssertEqual(waited.status, 0, "ten milliseconds were left")
		XCTAssertEqual(waited.waits.first, 20_000)
	}

	func testAnInterruptedReadGoesOn() throws {
		var interrupted = 0
		let answer = try role { answers in
			answers.give(.read, at: 1...1, when: { $0.size == 4096 }, .before { _ in interrupted += 1 })
			answers.give(.read, at: 1...1, when: { $0.size == 4096 }, .error(EINTR))
		}
		XCTAssertEqual(answer.status, 0)
		XCTAssertEqual(interrupted, 1)
	}

	/// The network's rules lie in the program's own folder.
	func testTheRulesAreReadBesideTheProgram() throws {
		let contents = programBundle().bundleURL.appendingPathComponent("Contents")
		try XCTSkipIf(FileManager.default.fileExists(atPath: contents.path), "this program has its own")
		XCTAssertNil(ManagedBootstrapDownload.bundledPolicy())
		let shared = LuaSourceSelection.driverSubpath.replacingOccurrences(of: "/macos", with: "/common")
		let rules = contents.appendingPathComponent("Resources/" + shared + "/core/network/data")
		try FileManager.default.createDirectory(at: rules, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: contents) }
		try Data("rules".utf8).write(to: rules.appendingPathComponent("proxy_policy.json"))
		XCTAssertEqual(ManagedBootstrapDownload.bundledPolicy(), Data("rules".utf8))
	}
}

private extension Data {
	/// A file of the tree that every system shares.
	init(contentsOfShared path: String) {
		var shared = URL(fileURLWithPath: #filePath)
		for _ in 0..<5 { shared.deleteLastPathComponent() }
		self = (try? Data(contentsOf: shared.appendingPathComponent("common/" + path))) ?? Data()
	}
}
#endif
