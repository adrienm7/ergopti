// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LoggerProtocolRefusalTests.swift

// ==============================================================================
// MODULE: Logger Protocol Refusal Tests
// DESCRIPTION:
// The exact answer the logger gives to each request: the driver decides from it
// whether to send again, to start again or to tell the user, so each refusal has
// its own reason and names the line it still expects.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LoggerProtocolRefusalTests: XCTestCase {
	private var folder: URL!
	private var processor: LoggerDatagramProcessor!
	private let day = "2026-08-14"

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("protocol " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		processor = LoggerDatagramProcessor(token: "secret")
	}
	override func tearDownWithError() throws { processor = nil; try FileManager.default.removeItem(at: folder) }

	private func send(_ fields: [String: Any?], padding: Int = 0) throws -> NSDictionary? {
		var request: [String: Any] = ["v": 1, "token": "secret", "session": "s1"]
		for (name, value) in fields { request[name] = value }
		var data = try JSONSerialization.data(withJSONObject: request)
		if padding > 0 { data.append(Data(repeating: 32, count: padding - data.count)) }
		return try processor.handle(data, sourceIsLoopback: true).map { try XCTUnwrap(JSONSerialization.jsonObject(with: $0) as? NSDictionary) }
	}
	private func answer(_ kind: String, session: String? = "s1", _ fields: [String: Any] = [:]) -> NSDictionary {
		var answer: [String: Any] = ["v": 1, "token": "secret", "kind": kind]
		if let session { answer["session"] = session }
		return answer.merging(fields) { $1 } as NSDictionary
	}
	private func configure(session: String = "s1", _ changes: [String: Any?] = [:]) throws -> NSDictionary? {
		try send(["kind": "configure", "session": session, "sequence": 0, "log_dir": folder.path, "retention_days": 14].merging(changes) { $1 })
	}
	private func record(_ sequence: Any?, _ changes: [String: Any?] = [:]) -> [String: Any?] {
		["sequence": sequence, "line": "line \(sequence ?? "")", "variant": "info", "calendar_date": day].merging(changes) { $1 }
	}
	private func sendRecord(_ sequence: Any?, _ changes: [String: Any?] = [:]) throws -> NSDictionary? {
		try send(record(sequence, changes).merging(["kind": "record"]) { $1 })
	}
	private func sendBatch(_ records: [[String: Any?]], session: String = "s1") throws -> NSDictionary? {
		try send(["kind": "batch", "session": session, "records": records.map { $0.compactMapValues { $0 } }])
	}
	private var written: String { (try? String(contentsOf: folder.appendingPathComponent(kLogUnifiedPrefix + day + kLogFileExtension), encoding: .utf8)) ?? "" }

	func testAnUnknownSenderGetsNoAnswerAtAll() throws {
		XCTAssertNil(try send(["token": "other", "kind": "configure"]))
		XCTAssertNil(try send(["token": nil]))
		XCTAssertNil(processor.handle(Data(), sourceIsLoopback: true))
		XCTAssertNil(processor.handle(Data("[]".utf8), sourceIsLoopback: true))
		XCTAssertNil(processor.handle(Data("{".utf8), sourceIsLoopback: true))
		XCTAssertFalse(processor.hasConfiguredSession)
	}

	func testAPacketIsBounded() throws {
		let largest = 60 * 1024, fields: [String: Any?] = ["kind": "configure", "sequence": 0, "log_dir": folder.path, "retention_days": 14]
		XCTAssertNil(try send(fields, padding: largest + 1))
		XCTAssertEqual(try send(fields, padding: largest), answer("ack", ["ack": 0]))
	}

	func testAnEnvelopeThatIsNotOursIsNamed() throws {
		let refused = answer("nack", session: nil, ["reason": "invalid_envelope"])
		let configuration: [String: Any?] = ["kind": "configure", "sequence": 0, "log_dir": folder.path, "retention_days": 14]
		for change: [String: Any?] in [["v": 2], ["v": true], ["v": nil], ["kind": 1], ["session": nil], ["session": ""]] {
			XCTAssertEqual(try send(configuration.merging(change) { $1 }), refused, "\(change)")
		}
		for byte in ["/", ":", "@", "[", "`", "{", " ", ".", "é", "^", ",", "\n"] {
			XCTAssertEqual(try send(configuration.merging(["session": "a" + byte]) { $1 }), refused, byte)
		}
		XCTAssertEqual(try send(configuration.merging(["session": String(repeating: "a", count: 129)]) { $1 }), refused)
		XCTAssertFalse(processor.hasConfiguredSession)
		var previous: String?
		for session in ["09AZaz-_", String(repeating: "a", count: 128)] {
			XCTAssertEqual(try configure(session: session, ["previous_session": previous]), answer("ack", session: session, ["ack": 0]))
			previous = session
		}
		XCTAssertEqual(try send(["kind": "other", "session": "s2"]), answer("nack", session: "s2", ["reason": "invalid_kind"]))
	}

	func testAConfigurationIsWholeAndDoesNotChangeWithinASession() throws {
		for change: [String: Any?] in [["sequence": 1], ["sequence": nil], ["log_dir": nil], ["log_dir": 1], ["retention_days": nil], ["retention_days": 1.5]] {
			XCTAssertEqual(try configure(change), answer("nack", ["reason": "invalid_configure"]), "\(change)")
		}
		XCTAssertFalse(processor.hasConfiguredSession)
		XCTAssertEqual(try configure(), answer("ack", ["ack": 0]))
		XCTAssertTrue(processor.hasConfiguredSession)
		XCTAssertEqual(try sendRecord(1), answer("ack", ["ack": 1]))
		XCTAssertEqual(try configure(), answer("ack", ["ack": 0]), "asked again")
		XCTAssertEqual(try sendRecord(2), answer("ack", ["ack": 2]), "the lines go on")
		let changed = answer("nack", ["reason": "config_changed_in_session"])
		XCTAssertEqual(try configure(["retention_days": 15]), changed)
		XCTAssertEqual(try configure(["log_dir": folder.path + "/x"]), changed)
		XCTAssertEqual(try configure(session: "s2"), answer("nack", session: "s2", ["reason": "session_transition_rejected"]))
		XCTAssertEqual(try configure(session: "s2", ["previous_session": "s0"]), answer("nack", session: "s2", ["reason": "session_transition_rejected"]))
		XCTAssertEqual(try configure(session: "s2", ["previous_session": "s1", "retention_days": 15]), answer("ack", session: "s2", ["ack": 0]))
		XCTAssertEqual(try configure(session: "s2", ["retention_days": 15]), answer("ack", session: "s2", ["ack": 0]))
		XCTAssertEqual(try sendRecord(3), answer("nack", ["reason": "stale_session"]))
	}

	func testARefusedFolderIsNamedToTheUserAndToTheDriver() throws {
		var refused: [LogDirectoryFailure] = []
		processor.configureRefusalHandler = { refused.append($0) }
		let failure = LogDirectoryFailure(path: "logs", refusal: .invalidPath)
		XCTAssertEqual(try configure(["log_dir": "logs"]), answer("nack", ["reason": "configure_failed", "detail": failure.diagnostic]))
		XCTAssertEqual(refused, [failure])
		XCTAssertFalse(processor.hasConfiguredSession)
		XCTAssertEqual(try configure(), answer("ack", ["ack": 0]))
		// The same folder, asked again once a file stands in its place.
		let moved = folder.path + " moved"
		XCTAssertEqual(rename(folder.path, moved), 0)
		try Data().write(to: folder)
		XCTAssertEqual(try configure()?["reason"] as? String, "configure_failed")
		XCTAssertEqual(refused.count, 2)
		try FileManager.default.removeItem(at: folder)
		XCTAssertEqual(rename(moved, folder.path), 0)
	}

	func testEachLineComesInItsOrder() throws {
		_ = try configure()
		for sequence: Any? in [nil, 0, -1, 1.5, "1", 9_007_199_254_740_992] {
			XCTAssertEqual(try sendRecord(sequence), answer("nack", ["reason": "invalid_sequence"]), "\(String(describing: sequence))")
		}
		for sequence in [2, 9_007_199_254_740_991] {
			XCTAssertEqual(try sendRecord(sequence), answer("nack", ["reason": "sequence_gap", "expected": 1]))
		}
		XCTAssertEqual(try sendRecord(1), answer("ack", ["ack": 1]))
		XCTAssertEqual(try sendRecord(1), answer("ack", ["ack": 1]))
		let rejected = answer("nack", ["reason": "record_rejected", "expected": 2])
		for change: [String: Any?] in [["line": nil], ["line": ""], ["line": 1], ["variant": nil], ["variant": "loud"], ["calendar_date": nil],
									   ["calendar_date": "2026-02-30"], ["topics": ["llm"]], ["topics": ["a": 1]], ["topics": 1]] {
			XCTAssertEqual(try sendRecord(2, change), rejected, "\(change)")
		}
		XCTAssertEqual(try sendRecord(2, ["topics": [String: Any]()]), answer("ack", ["ack": 2]), "an empty table is no topic")
		XCTAssertEqual(try sendRecord(3, ["topics": [String]()]), answer("ack", ["ack": 3]))
		XCTAssertEqual(written, "line 1\nline 2\nline 3\n")
	}

	func testABatchIsAllOrNothingUntilItIsWritten() throws {
		XCTAssertEqual(try sendBatch([record(1)]), answer("nack", ["reason": "stale_session"]), "before any configuration")
		_ = try configure()
		func rejected(_ expected: Int) -> NSDictionary { answer("nack", ["reason": "batch_rejected", "expected": expected]) }
		XCTAssertEqual(try sendBatch([]), rejected(1))
		XCTAssertEqual(try send(["kind": "batch", "records": 1]), rejected(1))
		XCTAssertEqual(try send(["kind": "batch"]), rejected(1))
		XCTAssertEqual(try sendBatch((1...65).map { record($0) }), rejected(1))
		XCTAssertEqual(try sendBatch([record(1), record(3)]), rejected(1))
		XCTAssertEqual(try sendBatch([record(1), record(1)]), rejected(1))
		XCTAssertEqual(try sendBatch([record(1), record(2, ["variant": "loud"])]), rejected(1))
		XCTAssertEqual(try sendBatch([record(0), record(1)]), rejected(1))
		XCTAssertEqual(try sendBatch([record(9_007_199_254_740_992)]), rejected(1))
		XCTAssertEqual(try sendBatch([record(2)]), answer("nack", ["reason": "sequence_gap", "expected": 1]))
		XCTAssertEqual(try sendBatch([record(9_007_199_254_740_991)]), answer("nack", ["reason": "sequence_gap", "expected": 1]))
		XCTAssertEqual(written, "")
		XCTAssertEqual(try sendBatch((1...64).map { record($0) }), answer("ack", ["ack": 64]))
		XCTAssertEqual(try sendBatch([record(64), record(65)]), answer("ack", ["ack": 65]), "what was written is not written again")
		XCTAssertEqual(try sendBatch([record(65)]), answer("ack", ["ack": 65]))
		XCTAssertEqual(written, (1...65).map { "line \($0)\n" }.joined())
		XCTAssertEqual(try sendBatch([record(67)]), answer("nack", ["reason": "sequence_gap", "expected": 66]))
		XCTAssertEqual(try sendBatch([record(66)], session: "s2"), answer("nack", session: "s2", ["reason": "stale_session"]))
	}

	func testABatchStoppedHalfwayNamesTheLineItExpects() throws {
		_ = try configure()
		// The errors file cannot be written: only the first line, which is not an error, is.
		let errors = folder.appendingPathComponent(kLogErrorsPrefix + day + kLogFileExtension)
		try FileManager.default.createDirectory(at: errors, withIntermediateDirectories: false)
		let batch = [record(1), record(2, ["variant": "error"]), record(3)]
		XCTAssertEqual(try sendBatch(batch), answer("nack", ["reason": "record_rejected", "expected": 2]))
		try FileManager.default.removeItem(at: errors)
		XCTAssertEqual(try sendBatch(batch), answer("ack", ["ack": 3]))
		XCTAssertEqual(written, "line 1\nline 2\nline 3\n")
		XCTAssertEqual(try String(contentsOf: errors, encoding: .utf8), "line 2\n")
	}

	func testASlowAnswerAndASlowCleaningAreReportedAfterwards() throws {
		var clock: TimeInterval = 0, step: TimeInterval = 0, reports: [String] = []
		processor = LoggerDatagramProcessor(token: "secret", uptime: { clock += step; return clock })
		processor.slowOperationReporter = { reports.append($0) }
		step = 0.499
		_ = try configure()
		processor.performDeferredMaintenance()
		XCTAssertEqual(reports, [], "just under the limit")
		step = 0.5
		_ = try configure()
		XCTAssertEqual(reports, [], "not before the answer is sent")
		processor.performDeferredMaintenance()
		XCTAssertEqual(reports.count, 2)
		XCTAssertTrue(reports[0].hasPrefix("native logger datagram of "), reports[0])
		XCTAssertTrue(reports[0].hasSuffix(" bytes took 500 ms: 0 record(s), 0 file open(s), lock wait 0 ms, write 0 ms"), reports[0])
		XCTAssertEqual(reports[1], "native logger retention pass took 500 ms")
		processor.performDeferredMaintenance()
		XCTAssertEqual(reports.count, 2, "each is said once")
		_ = try sendRecord(1)
		_ = try sendRecord(2)
		processor.performDeferredMaintenance()
		XCTAssertTrue(reports[2].contains(" 1 record(s), 0 file open(s), "), "one packet's cost, not the sum: \(reports[2])")
	}

	// ==================================
	// ===== 1.1) The socket itself =====
	// ==================================

	func testTheLauncherLearnsOnceThatTheLoggerIsReadyOrRefused() throws {
		let files = openFileCount()
		do {
			let worker = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { _ in }))
			XCTAssertEqual(worker.endpoint.token.count, 32)
			XCTAssertTrue(worker.endpoint.token.allSatisfy(\.isHexDigit))
			let ready = expectation(description: "ready"), refused = expectation(description: "refused")
			worker.setConfigureRefusalHandler { XCTAssertEqual($0.path, "logs"); refused.fulfill() }
			worker.setBootstrapReadyHandler { ready.fulfill() }
			let client = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
			defer { Darwin.close(client) }
			var address = sockaddr_in()
			address.sin_family = sa_family_t(AF_INET)
			address.sin_port = worker.endpoint.port.bigEndian
			address.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
			let connected = withUnsafePointer(to: &address) {
				$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(client, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
			}
			XCTAssertEqual(connected, 0)
			var limit = timeval(tv_sec: 10, tv_usec: 0)
			XCTAssertEqual(setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size)), 0)
			func ask(_ directory: String) throws -> String? {
				let request = try JSONSerialization.data(withJSONObject: ["v": 1, "token": worker.endpoint.token, "kind": "configure", "session": "s1",
					"sequence": 0, "log_dir": directory, "retention_days": 14] as [String: Any])
				XCTAssertEqual(request.withUnsafeBytes { Darwin.send(client, $0.baseAddress, $0.count, 0) }, request.count)
				var bytes = [UInt8](repeating: 0, count: 4096)
				let count = Darwin.recv(client, &bytes, bytes.count, 0)
				return count <= 0 ? nil : (try JSONSerialization.jsonObject(with: Data(bytes.prefix(count))) as? [String: Any])?["kind"] as? String
			}
			XCTAssertEqual(try ask("logs"), "nack")
			wait(for: [refused], timeout: 10)
			XCTAssertEqual(try ask(folder.path), "ack")
			XCTAssertEqual(try ask(folder.path), "ack")
			wait(for: [ready], timeout: 10)
			// Asked for once it is already so.
			let late = try XCTUnwrap(LoggerDatagramWorker(slowOperationReporter: { _ in }))
			late.stop()
			late.stop()
			worker.stop()
		}
		let deadline = Date().addingTimeInterval(10)
		while openFileCount() != files, Date() < deadline { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertEqual(openFileCount(), files)
	}
}
